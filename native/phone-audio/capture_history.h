#pragma once
#include "pcm_queue.h"
#include "phone_audio.h"
#include <array>

// Bounded retained PCM, indexed by captured time in the game clock domain.
// A missing packet remains a hole until that packet arrives. Reading a
// window has no effect on subsequent readers or on the live monitoring FIFO.
class CaptureHistory {
public:
  enum class Gate : uint8_t { unknown, below, above, recoverable };

private:
  static constexpr uint32_t samplesPerPacket = 480;
  static constexpr uint32_t packetCount = 128;
  struct Packet {
    int64_t endUs = 0;
    uint32_t sequence = 0, firstSample = 0, captureEpoch = 0;
    Gate gate = Gate::unknown;
    std::array<int16_t, samplesPerPacket> samples{};
  };
  std::array<Packet, packetCount> packets{};
  uint32_t newestSequence = 0;
  uint32_t newestEpoch = 0;
  int64_t newestEndUs = 0, lastProgressUs = 0, captureStartUs = 0;
  bool started = false;

public:
  enum class Update { unavailable, retained, restarted, superseded };

  // Direct PCM appends a little-endian host timestamp and capture epoch to UAP1.
  static constexpr size_t pcmBytes = 980;
  static constexpr size_t stampedPcmBytes = pcmBytes + 12;
  static constexpr size_t gatedPcmBytes = stampedPcmBytes + 1;

  Update pushStamped(const uint8_t *data, size_t size, int64_t hostNowUs) {
    if (size != stampedPcmBytes && size != gatedPcmBytes) return Update::unavailable;
    const auto stamp = uint64_t(PcmQueue::u32(data + pcmBytes)) |
      (uint64_t(PcmQueue::u32(data + pcmBytes + 4)) << 32);
    const auto captureEpoch = PcmQueue::u32(data + pcmBytes + 8);
    if (stamp > INT64_MAX || captureEpoch == 0) return Update::unavailable;
    const auto gate = size == gatedPcmBytes ? data[stampedPcmBytes] : 0;
    if (gate > static_cast<uint8_t>(Gate::recoverable)) return Update::unavailable;
    return push(data, pcmBytes, static_cast<int64_t>(stamp), hostNowUs, captureEpoch, static_cast<Gate>(gate));
  }

  Update push(const uint8_t *data, size_t size, int64_t endUs, int64_t hostNowUs,
              uint32_t captureEpoch = 0, Gate gate = Gate::unknown) {
    if (!PcmQueue::validPacket(data, size) || endUs <= 0 || hostNowUs <= 0)
      return Update::unavailable;
    // A timed packet that predates a verified restart must stay out of both
    // buffers, even if it is too old for the retained capture window.
    if (started && (endUs < captureStartUs ||
        (captureEpoch != newestEpoch && endUs <= newestEndUs))) return Update::superseded;
    if (endUs < hostNowUs - 1500000 || endUs > hostNowUs + 50000) return Update::unavailable;
    const auto sequence = PcmQueue::u32(data + 4);
    auto &packet = packets[sequence % packetCount];
    const auto delta = static_cast<int32_t>(sequence - newestSequence);
    auto update = Update::retained;
    if (started) {
      const bool newerCapture = endUs > newestEndUs;
      const bool changedEpoch = captureEpoch != newestEpoch;
      // A delivery stall alone does not invalidate a stream whose sequence advances.
      const bool stalled = delta <= 0 && hostNowUs - lastProgressUs > 250000;

      if (newerCapture && (changedEpoch || stalled)) {
        packets = {};
        started = false;
        captureStartUs = endUs;
        update = Update::restarted;
      } else {
        if (delta <= -static_cast<int32_t>(packetCount)) return Update::unavailable;
        if (packet.endUs && packet.sequence == sequence)
          return packet.captureEpoch == captureEpoch && packet.endUs == endUs
            ? Update::retained : Update::unavailable;
        // An older timestamp can fill a hole, but cannot move the front.
        if ((delta > 0) != newerCapture) return Update::unavailable;
        if (delta >= static_cast<int32_t>(packetCount)) packets = {};
      }
    }
    if (!started || delta > 0) {
      started = true;
      newestSequence = sequence;
      newestEpoch = captureEpoch;
      newestEndUs = endUs;
      lastProgressUs = hostNowUs;
    }
    packet.endUs = endUs;
    packet.sequence = sequence;
    packet.firstSample = PcmQueue::u32(data + 16);
    packet.captureEpoch = captureEpoch;
    packet.gate = gate;
    for (uint32_t i = 0; i < samplesPerPacket; ++i) {
      const auto sample = uint16_t(data[20 + 2*i]) | (uint16_t(data[21 + 2*i]) << 8);
      packet.samples[i] = static_cast<int16_t>(sample);
    }
    return update;
  }

  bool read(int64_t targetEndUs, int16_t *out, uint32_t count, Gate *gate = nullptr,
            usce_pa_cursor *cursor = nullptr) {
    if (!out || !count || count > 4096 || targetEndUs <= 0) return false;
    const Packet *end = nullptr;
    int64_t best = 7001;
    const Packet *bracketEnd = nullptr;
    uint32_t bracketSkip = 0;
    for (const auto &packet : packets) {
      if (!packet.endUs || newestSequence - packet.sequence >= packetCount) continue;
      // The caller bounds both clocks to the game session's monotonic range.
      const auto delta = packet.endUs - targetEndUs;
      const auto distance = delta < 0 ? -delta : delta;
      if (distance < best) { end = &packet; best = distance; }
      if (delta < 0 || delta >= 20000 || (bracketEnd && packet.endUs >= bracketEnd->endUs)) continue;
      const auto &previous = packets[(packet.sequence - 1) % packetCount];
      const auto step = packet.endUs - previous.endUs;
      if (!contiguous(previous, packet) || !validTimeStep(step) || delta >= step) continue;
      bracketEnd = &packet;
      bracketSkip = static_cast<uint32_t>((delta * samplesPerPacket + step / 2) / step);
    }
    uint32_t skip = 0;
    if (bracketEnd) {
      end = bracketEnd;
      skip = bracketSkip;
    }
    if (!end) return false;
    const auto chunks = (count + skip + samplesPerPacket - 1) / samplesPerPacket;
    for (uint32_t i = 1; i < chunks; ++i) {
      const auto &next = packets[(end->sequence - i + 1) % packetCount];
      const auto &prev = packets[(end->sequence - i) % packetCount];
      if (!contiguous(prev, next)) return false;
    }
    if (cursor) *cursor = {end->firstSample + samplesPerPacket - skip, end->captureEpoch,
                           bracketEnd ? 0u : 1u};
    bool unknown = false, above = false, recoverable = false;
    for (uint32_t remaining = count, i = 0; remaining != 0; ++i) {
      const auto &packet = packets[(end->sequence - i) % packetCount];
      const auto take = std::min(remaining, samplesPerPacket - skip);
      if (take == samplesPerPacket && gate) {
        unknown |= packet.gate == Gate::unknown;
        above |= packet.gate == Gate::above;
        recoverable |= packet.gate == Gate::recoverable;
      }
      remaining -= take;
      const auto stop = packet.samples.end() - skip;
      std::copy(stop - take, stop, out + remaining);
      skip = 0;
    }
    if (gate) *gate = above ? Gate::above : (unknown || count < 2 * samplesPerPacket) ? Gate::unknown :
      recoverable ? Gate::recoverable : Gate::below;
    return true;
  }
private:
  static bool contiguous(const Packet &a, const Packet &b) {
    // Source continuity is distinct from the quality of its wall-clock fit.
    // Keep the legacy timestamp check when the sender has no explicit epoch.
    return consecutiveSamples(a,b) && a.captureEpoch == b.captureEpoch &&
      (b.captureEpoch || validTimeStep(b.endUs - a.endUs));
  }
  static bool consecutiveSamples(const Packet &a, const Packet &b) {
    return a.endUs && b.endUs && b.sequence - a.sequence == 1 &&
      b.firstSample - a.firstSample == samplesPerPacket;
  }
  static bool validTimeStep(int64_t step) {
    return step >= 4000 && step <= 20000;
  }
};
