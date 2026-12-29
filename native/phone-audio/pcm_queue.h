#pragma once
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <deque>
#include <mutex>
#include <vector>

// Pure packet/buffer logic; shared by the receiver and its regression tests.
class PcmQueue {
  const uint8_t marker;
public:
  explicit PcmQueue(bool calibration = false) : marker(calibration ? 'C' : 'P') {}
  using Clock = std::chrono::steady_clock;
  static constexpr size_t limit = 9600; // 200 ms, drop oldest on overload.
  struct Sample { int16_t value; uint8_t gate; };
  std::deque<Sample> samples;
  uint64_t packets = 0, gaps = 0, rejected = 0, duplicates = 0, dropped = 0;
  bool haveSequence = false;
  uint32_t sequence = 0;
  uint32_t endSampleCounter = 0, readEndSampleCounter = 0;
  uint32_t captureGeneration = 1;
  uint32_t missingPackets = 0;
  Clock::time_point last{};
  float peak = 0;
  double maxPacketIntervalMs = 0, maxQueuedMs = 0;
  static uint32_t u32(const uint8_t *p) {
    return uint32_t(p[0]) | (uint32_t(p[1]) << 8) | (uint32_t(p[2]) << 16) | (uint32_t(p[3]) << 24);
  }
  static bool validPacket(const uint8_t *data, size_t size, uint8_t marker = 'P') {
    return size == 980 && data[0] == 'U' && data[1] == 'A' &&
      data[2] == marker && data[3] == '1' && u32(data + 8) == 48000 && u32(data + 12) == 480;
  }
  void reset() {
    if (haveSequence) advanceCaptureGeneration();
    samples.clear(); haveSequence = false; peak = 0; last = {};
    endSampleCounter = readEndSampleCounter = missingPackets = 0;
  }
  bool push(const uint8_t *data, size_t size, Clock::time_point now = Clock::now(), uint8_t gate = 0) {
    if (!validPacket(data, size, marker)) { ++rejected; return false; }
    const auto seq = u32(data + 4), count = u32(data + 12);
    // Forget the old timeline after a stall; never score old buffered sound.
    if (last != Clock::time_point{}) {
      maxPacketIntervalMs = std::max(maxPacketIntervalMs, std::chrono::duration<double, std::milli>(now - last).count());
      if (now - last > std::chrono::milliseconds(250)) reset();
    }
    if (haveSequence) {
      const int32_t delta = static_cast<int32_t>(seq - sequence);
      if (delta <= 0) { ++duplicates; return false; }
      // Bit zero is the newest packet. Preserve inserted silence in FIFO comparisons.
      missingPackets = delta > 11 ? 0 : (missingPackets << delta) | ((1u << delta) - 2);
      if (delta > 1) {
        gaps += uint32_t(delta - 1);
        // Preserve short gaps as silence. Large gaps restart the live window.
        if (delta <= 11) samples.insert(samples.end(), size_t(delta - 1) * 480, {0, 0});
        else {
          samples.clear();
          advanceCaptureGeneration();
        }
      }
    }
    peak = 0;
    for (uint32_t i = 0; i < count; ++i) {
      const uint16_t value = uint16_t(data[20 + i * 2]) | (uint16_t(data[21 + i * 2]) << 8);
      const auto sample = static_cast<int16_t>(value);
      samples.push_back({sample, gate});
      peak = std::max(peak, std::abs(float(sample)) / 32768.f);
    }
    if (samples.size() > limit) {
      advanceCaptureGeneration();
      while (samples.size() > limit) { samples.pop_front(); ++dropped; }
    }
    maxQueuedMs = std::max(maxQueuedMs, samples.size() / 48.0);
    last = now; sequence = seq; haveSequence = true; ++packets;
    endSampleCounter = u32(data + 16) + count;
    return true;
  }
  int32_t read(int16_t *out, int32_t capacity, Clock::time_point now = Clock::now(), uint8_t *gates = nullptr) {
    if (last == Clock::time_point{} || now - last > std::chrono::milliseconds(250)) { reset(); return 0; }
    const auto count = std::min(samples.size(), size_t(capacity));
    for (size_t i = 0; i < count; ++i) {
      out[i] = samples.front().value;
      if (gates) gates[i] = samples.front().gate;
      samples.pop_front();
    }
    if (count) readEndSampleCounter = endSampleCounter - uint32_t(samples.size());
    return int32_t(count);
  }
private:
  void advanceCaptureGeneration() {
    // Zero is reserved for callers using an older receiver library.
    if (++captureGeneration == 0) ++captureGeneration;
  }
};
