#include "pcm_queue.h"
#include "capture_history.h"
#include "game_clock.h"
#include "phone_audio.h"
#include "pitch_link.h"
#include <cassert>
#include <iostream>
#include <string>
#include <thread>
static std::string base64(const std::vector<uint8_t> &bytes) {
  const char *alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  std::string text;
  for (size_t i = 0; i < bytes.size(); i += 3) {
    const uint32_t value = (uint32_t(bytes[i]) << 16) |
      (i + 1 < bytes.size() ? uint32_t(bytes[i+1]) << 8 : 0) |
      (i + 2 < bytes.size() ? bytes[i+2] : 0);
    text += alphabet[(value >> 18) & 63]; text += alphabet[(value >> 12) & 63];
    text += i + 1 < bytes.size() ? alphabet[(value >> 6) & 63] : '=';
    text += i + 2 < bytes.size() ? alphabet[value & 63] : '=';
  }
  return text;
}
static std::vector<uint8_t> packet(uint32_t sequence) {
  std::vector<uint8_t> p(980);
  p[0] = 'U'; p[1] = 'A'; p[2] = 'P'; p[3] = '1';
  auto put = [&](int offset, uint32_t v) { for (int i = 0; i < 4; ++i) p[offset+i] = uint8_t(v >> (8*i)); };
  put(4, sequence); put(8, 48000); put(12, 480);
  put(16, sequence * 480);
  for (int i = 0; i < 480; ++i) { p[20+i*2] = 0; p[21+i*2] = 64; }
  return p;
}
static void pitchTransport() {
  using Json = nlohmann::json;
  PitchLink link;
  link.select(1);
  Json plan = {{"type","audio.pitch.window"},{"beat",14},{"slot",2},
    {"playerId","owner"},{"targetEndUs",300000},{"count",4096}};
  assert(link.prepare(plan, 100000));
  assert(plan.at("requestId") == -1);
  // An unsigned out-of-range ack must not cancel the negative window ID.
  link.accept({{"type","audio.pitch.ack"},{"seq",UINT64_MAX}});
  Json reply = {{"type","audio.pitch.prepared"},{"beat",14},{"targetEndUs",300000},
    {"requestId",plan.at("requestId")},{"valid",true},{"aboveHalf",true},
    {"gate",3},{"toneAbs",33},{"recoverableTone",9},{"peak",30000},{"hash",123},
    {"tail",999},{"captureEpoch",7},{"endSample",4096},{"playerId","other"},{"slot",1}};
  reply["beat"] = 15;
  link.accept(reply);
  assert(link.poll(399999,true).is_null());
  reply["beat"] = 14;
  link.accept(reply);
  link.accept(reply);
  auto answer = link.poll(399999,true);
  assert(answer.at("playerId") == "owner" && answer.at("slot") == 2);
  assert(link.poll(400000,true).is_null());
  assert(link.prepare(plan,100000));
  link.accept(reply); // stale ID
  assert(link.poll(399999,true).is_null());
  auto retry = link.poll(400000,true);
  assert(!retry.contains("requestId") && retry.at("targetEndUs") == 300000);
  plan["recovery"] = 31;
  assert(link.prepare(plan,410000));
  reply["requestId"] = plan.at("requestId");
  reply["recovery"] = 7;
  link.accept(reply);
  assert(link.poll(410001,true).at("recovery") == 31);
  plan["beat"] = -129;
  assert(link.prepare(plan,420000));
  reply["requestId"] = plan.at("requestId");
  reply["beat"] = -129;
  reply["choirTone"] = 9;
  reply["rms"] = 32769;
  link.accept(reply);
  assert(link.poll(420001,true).is_null());
  reply["rms"] = 2000;
  link.accept(reply);
  assert(link.poll(420002,true).at("rms") == 2000);
  Json result = {{"type","audio.pitch.result"},{"seq",42}};
  assert(link.prepare(result,500000));
  link.accept({{"type","audio.pitch.ack"},{"seq",42}});
  assert(link.poll(500001,false).is_null());
  assert(link.prepare(result,600000));
  assert(link.poll(600001,false).at("seq") == 42);
  for (int i=0; i<64; ++i) assert(link.prepare(plan,700000));
  assert(!link.prepare(plan,700000));
  link.select(2);
  assert(link.poll(800000,false).is_null());
}

int main() {
  pitchTransport();
  GameClockAnchor anchor;
  const auto epoch = GameClockAnchor::Clock::time_point{};
  assert(!anchor.ready);
  anchor.set(123456000, epoch);
  assert(anchor.ready);
  assert(anchor.nowUs(epoch + std::chrono::microseconds(137)) == 123456137);
  assert(anchor.nowUs(epoch + std::chrono::seconds(3)) == 126456000);
  anchor.set(99000000, epoch + std::chrono::seconds(4));
  assert(anchor.nowUs(epoch + std::chrono::milliseconds(4001)) == 99001000);
  anchor.set(0, epoch);
  assert(!anchor.ready);

  PcmQueue q;
  auto now = PcmQueue::Clock::now();
  auto p = packet(1);
  assert(q.push(p.data(), p.size(), now));
  assert(q.peak == 0.5f);
  assert(!q.push(p.data(), p.size(), now));
  p = packet(3); assert(q.push(p.data(), p.size(), now));
  assert(q.gaps == 1 && q.samples.size() == 1440);
  int16_t out[9600];
  assert(q.read(out, 9600, now) == 1440);
  assert(q.readEndSampleCounter == 4 * 480);
  assert(out[0] == 16384 && out[480] == 0 && out[960] == 16384);
  PcmQueue gatedQueue;
  p = packet(1); assert(gatedQueue.push(p.data(), p.size(), now, 3));
  p = packet(3); assert(gatedQueue.push(p.data(), p.size(), now, 2));
  uint8_t gates[9600];
  assert(gatedQueue.read(out, 9600, now, gates) == 1440);
  assert(gates[479] == 3 && gates[480] == 0 && gates[960] == 2);
  assert(out[0] == 16384 && out[480] == 0 && out[960] == 16384);
  const auto continuousCapture = q.captureGeneration;
  p = packet(20);
  assert(q.push(p.data(), p.size(), now));
  assert(q.captureGeneration != continuousCapture);
  assert(q.read(out, 240, now) == 240);
  assert(q.readEndSampleCounter == 20 * 480 + 240);
  assert(q.read(out, 240, now) == 240);
  assert(q.readEndSampleCounter == 21 * 480);
  p[8] = 0; assert(!q.push(p.data(), p.size(), now));
  const auto beforeOverflow = q.captureGeneration;
  for (int i = 21; i < 49; ++i) { p = packet(i); assert(q.push(p.data(), p.size(), now)); }
  assert(q.samples.size() == PcmQueue::limit && q.dropped > 0);
  assert(q.captureGeneration != beforeOverflow);
  const auto beforeStall = q.captureGeneration;
  assert(q.read(out, 9600, now + std::chrono::milliseconds(251)) == 0);
  assert(q.captureGeneration != beforeStall);
  p = packet(0xffffffff); assert(q.push(p.data(), p.size(), now));
  p = packet(0); assert(q.push(p.data(), p.size(), now));
  p = packet(1); p.resize(24); assert(!q.push(p.data(), p.size(), now));
  CaptureHistory history;
  p = packet(1); history.push(p.data(), p.size(), 1010000, 1040000);
  p = packet(3);
  for (int i = 0; i < 480; ++i) p[21 + i*2] = 32;
  history.push(p.data(), p.size(), 1030000, 1040000);
  assert(history.read(1030000, out, 480));
  assert(!history.read(1030000, out, 1000));
  p = packet(2); history.push(p.data(), p.size(), 1020000, 1045000);
  assert(history.read(1030000, out, 1000));
  assert(out[0] == 16384 && out[999] == 8192);
  assert(history.read(1025000, out, 480));
  assert(out[239] == 16384 && out[240] == 8192);
  assert(history.read(1020000, out, 600)); // Historical selection is independent of newest packet.
  p = packet(4); history.push(p.data(), p.size(), 1060000, 1070000);
  assert(!history.read(1060000, out, 600)); // Timeline break even with consecutive sequence numbers.
  assert(!history.read(1075000, out, 480));
  CaptureHistory sourceClock;
  p = packet(1); sourceClock.push(p.data(), p.size(), 1010000, 1040000, 1);
  p = packet(2); sourceClock.push(p.data(), p.size(), 1040000, 1050000, 1);
  // Consecutive source PCM can cross a noisy timestamp correction.
  assert(sourceClock.read(1040000, out, 960));
  p = packet(3); sourceClock.push(p.data(), p.size(), 1050000, 1060000, 2);
  // A real capture interruption still rejects a window that spans it, even
  // when the timestamps look continuous.
  assert(!sourceClock.read(1050000, out, 960));
  CaptureHistory restarted;
  using CaptureUpdate = CaptureHistory::Update;
  p = packet(5000);
  assert(restarted.push(p.data(), p.size(), 1000000, 1000000, 1) == CaptureUpdate::retained);
  p = packet(0);
  assert(restarted.push(p.data(), p.size(), 990000, 1400000, 1) == CaptureUpdate::unavailable);
  assert(restarted.push(p.data(), p.size(), 1010000, 1010000, 1) == CaptureUpdate::unavailable);
  assert(restarted.push(p.data(), p.size(), 1300000, 1300000, 1) == CaptureUpdate::restarted);
  assert(restarted.read(1300000, out, 480));
  assert(!restarted.read(1000000, out, 480));
  CaptureHistory directCapture;
  p = packet(1);
  p.resize(CaptureHistory::stampedPcmBytes);
  const auto directStamp = uint64_t{1} << 33;
  for (size_t i = 0; i < 8; ++i)
    p[CaptureHistory::pcmBytes + i] = static_cast<uint8_t>(directStamp >> (8 * i));
  p[CaptureHistory::pcmBytes + 8] = 1;
  directCapture.pushStamped(p.data(), p.size() - 1, directStamp + 10000);
  assert(!directCapture.read(directStamp, out, 480));
  directCapture.pushStamped(p.data(), p.size(), directStamp + 10000);
  assert(directCapture.read(directStamp, out, 480));
  assert(out[0] == 16384);
  using Gate = CaptureHistory::Gate;
  CaptureHistory gatedHistory;
  auto pushGated = [&](uint32_t sequence, Gate gate) {
    auto bytes = packet(sequence);
    const auto endUs = uint64_t{1000000} + sequence * 10000;
    bytes.resize(CaptureHistory::gatedPcmBytes);
    for (size_t i = 0; i < 8; ++i)
      bytes[CaptureHistory::pcmBytes + i] = static_cast<uint8_t>(endUs >> (8 * i));
    bytes[CaptureHistory::pcmBytes + 8] = 1;
    bytes.back() = static_cast<uint8_t>(gate);
    gatedHistory.pushStamped(bytes.data(), bytes.size(), endUs + 10000);
  };
  pushGated(1, Gate::unknown);
  pushGated(2, Gate::recoverable);
  pushGated(3, Gate::below);
  pushGated(4, Gate::above);
  Gate gate = Gate::unknown;
  assert(gatedHistory.read(1020000, out, 960, &gate) && gate == Gate::unknown);
  assert(gatedHistory.read(1030000, out, 960, &gate) && gate == Gate::recoverable);
  assert(gatedHistory.read(1035000, out, 960, &gate) && gate == Gate::below);
  assert(gatedHistory.read(1040000, out, 960, &gate) && gate == Gate::above && out[959] == 16384);
  // A sequence number alone cannot identify a duplicate on the relay path.
  p = packet(3);
  assert(history.push(p.data(), p.size(), 1030000, 1070000) == CaptureUpdate::retained);
  assert(history.push(p.data(), p.size(), 1030001, 1070000) == CaptureUpdate::unavailable);
  assert(history.push(p.data(), p.size(), 1030000, 1070000, 2) == CaptureUpdate::superseded);
  assert(history.read(1030000, out, 480) && out[0] == 8192);

  auto receiver = usce_pa_create("ipc://", "");
  assert(receiver);
  assert(usce_pa_signal(receiver, "{\"type\":\"bridge.ready\",\"displayCode\":null}") == 0);
  assert(usce_pa_signal(receiver, "not json") == -1);
  assert(usce_pa_signal(receiver, "{\"type\":\"room.created\",\"displayCode\":\"TEST\"}") == 0);
  const auto timedPcm = [](int seq, int64_t stamp, const char *player = "", int epoch = 1) {
    return std::string("{\"type\":\"audio.pcm\",\"slot\":1,\"playerId\":\"") + player +
      "\",\"captureEpoch\":" + std::to_string(epoch) + ",\"captureEndHostUs\":" + std::to_string(stamp) +
      ",\"pcm\":\"" + base64(packet(seq)) + "\"}";
  };
  const auto unstamped = [](int seq) {
    return std::string("{\"type\":\"audio.pcm\",\"slot\":1,\"pcm\":\"") + base64(packet(seq)) + "\"}";
  };
  auto boundReceiver = usce_pa_create("ipc://", "");
  assert(boundReceiver);
  usce_pa_set_clock(boundReceiver, 2000000);
  assert(usce_pa_poll_owner(boundReceiver, "alice", out, 9600, nullptr, nullptr) == -1);
  assert(usce_pa_poll_owner(boundReceiver, "", out, 9600, nullptr, nullptr) == -1);
  assert(usce_pa_signal(boundReceiver, R"({"type":"player.assigned","slot":1,"playerId":"alice"})") == 0);
  assert(usce_pa_signal(boundReceiver, timedPcm(3, 1980000, "alice").c_str()) == 0);
  // Closing an ICE attempt must not discard live relay data for this owner.
  // Assigning Alice started generation 1.
  assert(usce_pa_signal(boundReceiver, R"({"type":"native.peer_closed","generation":1})") == 0);
  assert(usce_pa_poll_owner(boundReceiver, "bob", out, 9600, nullptr, nullptr) == -1);
  assert(usce_pa_poll_owner(boundReceiver, "alice", out, 9600, nullptr, nullptr) == 480);
  assert(usce_pa_capture_window_owner(boundReceiver, "alice", 1980000, out, 480, nullptr) == 1);
  usce_pa_cursor cursor{};
  assert(usce_pa_window_cursor(boundReceiver, "bob", 1980000, out, 480, nullptr, &cursor) == -1);
  assert(usce_pa_signal(boundReceiver, timedPcm(4, 1990000, "alice").c_str()) == 0);
  assert(usce_pa_window_cursor(boundReceiver, "alice", 1985000, out, 480, nullptr, &cursor) == 1);
  assert(cursor.end_sample == 4 * 480 + 240 && cursor.epoch == 1 && cursor.flags == 0);
  assert(usce_pa_window_cursor(boundReceiver, "alice", 1995000, out, 480, nullptr, &cursor) == 1);
  assert(cursor.end_sample == 5 * 480 && cursor.flags == 1);
  assert(usce_pa_signal(boundReceiver, timedPcm(6, 2010000, "alice").c_str()) == 0);
  assert(usce_pa_poll_cursor(boundReceiver, "bob", out, 9600, nullptr, nullptr, &cursor) == -1);
  assert(usce_pa_poll_cursor(boundReceiver, "alice", out, 9600, nullptr, nullptr, &cursor) == 1440);
  assert(cursor.end_sample == 7 * 480 && cursor.epoch == 1 && cursor.flags == 2);
  assert(out[480] == 0 && out[960] == 16384);
  assert(usce_pa_signal(boundReceiver, R"({"type":"player.disconnected","playerId":"alice"})") == 0);
  assert(usce_pa_capture_window_owner(boundReceiver, "alice", 1980000, out, 480, nullptr) == -1);
  assert(usce_pa_signal(boundReceiver, R"({"type":"player.assigned","slot":1,"playerId":"bob"})") == 0);
  assert(usce_pa_signal(boundReceiver, timedPcm(4, 1990000, "alice").c_str()) == 0);
  assert(usce_pa_poll_owner(boundReceiver, "bob", out, 9600, nullptr, nullptr) == 0);
  assert(usce_pa_signal(boundReceiver, timedPcm(4, 1990000, "bob").c_str()) == 0);
  assert(usce_pa_poll_owner(boundReceiver, "alice", out, 9600, nullptr, nullptr) == -1);
  assert(usce_pa_capture_window_owner(boundReceiver, "alice", 1990000, out, 480, nullptr) == -1);
  assert(usce_pa_poll_owner(boundReceiver, "bob", out, 9600, nullptr, nullptr) == 480);
  assert(usce_pa_signal(boundReceiver, R"({"type":"player.assigned","slot":1,"playerId":"alice"})") == 0);
  assert(usce_pa_signal(boundReceiver, timedPcm(5, 1999500, "alice").c_str()) == 0);
  assert(usce_pa_capture_window_owner(boundReceiver, "alice", 1990000, out, 480, nullptr) == 0);
  assert(usce_pa_capture_window_owner(boundReceiver, "alice", 1999500, out, 480, nullptr) == 1);
  assert(usce_pa_poll_owner(boundReceiver, "alice", out, 9600, nullptr, nullptr) == 480);
  // A full PCM backlog must never hide an ownership change.
  for (int i = 0; i < 128; ++i)
    assert(usce_pa_signal(boundReceiver, R"({"type":"audio.pcm","slot":1,"playerId":"alice"})") == 0);
  assert(usce_pa_signal(boundReceiver, R"({"type":"player.assigned","slot":1,"playerId":"bob"})") == 0);
  assert(usce_pa_poll_owner(boundReceiver, "alice", out, 9600, nullptr, nullptr) == -1);
  assert(usce_pa_poll_owner(boundReceiver, "bob", out, 9600, nullptr, nullptr) == 0);
  char overflowStatus[4096];
  assert(usce_pa_status(boundReceiver, overflowStatus, sizeof(overflowStatus)) > 0);
  assert(std::string(overflowStatus).find(R"("droppedEvents":1)") != std::string::npos);
  for (int i = 0; i < 129; ++i)
    assert(usce_pa_signal(boundReceiver, R"({"type":"heartbeat"})") == 0);
  assert(usce_pa_poll_owner(boundReceiver, "bob", out, 9600, nullptr, nullptr) == -1);
  usce_pa_destroy(boundReceiver);
  assert(usce_pa_signal(receiver, unstamped(0).c_str()) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 480);
  usce_pa_set_clock(receiver, 2000000);
  assert(usce_pa_signal(receiver, unstamped(1).c_str()) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 480);
  assert(usce_pa_signal(receiver, timedPcm(2, 100000).c_str()) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 480);
  assert(usce_pa_capture_window(receiver, 100000, out, 480) != 1);
  assert(usce_pa_signal(receiver, timedPcm(3, 1980000).c_str()) == 0);
  uint32_t generation = 0;
  assert(usce_pa_poll_generation(receiver, out, 200, &generation) == 200);
  assert(generation != 0);
  const auto firstGeneration = generation;
  assert(usce_pa_poll_generation(receiver, out, 9600, &generation) == 280);
  assert(generation == firstGeneration);
  assert(out[0] == 16384);
  auto calibrationPacket = packet(4);
  calibrationPacket[2] = 'C';
  const auto calibrationMessage = std::string("{\"type\":\"audio.calibration.pcm\",\"slot\":1,\"pcm\":\"") + base64(calibrationPacket) + "\"}";
  const auto wronglyLabelled = std::string("{\"type\":\"audio.pcm\",\"slot\":1,\"pcm\":\"") + base64(calibrationPacket) + "\"}";
  assert(usce_pa_signal(receiver, calibrationMessage.c_str()) == 0);
  assert(usce_pa_signal(receiver, wronglyLabelled.c_str()) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 0); // Calibration cannot become a singing sample.
  assert(usce_pa_poll_calibration(receiver, out, 9600) == 480);
  assert(out[0] == 16384);
  assert(usce_pa_signal(receiver, timedPcm(4, 1990000).c_str()) == 0);
  assert(usce_pa_poll_calibration(receiver, out, 9600) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 480); // Same sequence, independent queues.
  assert(usce_pa_capture_window(receiver, 1990000, out, 480) == 1);
  char status[4096];
  assert(usce_pa_status(receiver, status, sizeof(status)) > 0);
  assert(std::string(status).find("TEST") != std::string::npos);
  assert(usce_pa_event(receiver, status, sizeof(status)) == 0);
  assert(usce_pa_signal(receiver, timedPcm(5000, 2000000).c_str()) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 480);
  std::this_thread::sleep_for(std::chrono::milliseconds(300));
  usce_pa_set_clock(receiver, 2300000);
  assert(usce_pa_signal(receiver, timedPcm(0, 2300000).c_str()) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 480);
  assert(usce_pa_capture_window(receiver, 2300000, out, 480) == 1);
  assert(usce_pa_capture_window(receiver, 2000000, out, 480) != 1);
  assert(usce_pa_signal(receiver, timedPcm(5000, 2300000).c_str()) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 480);
  // A positively identified new source epoch recovers even before the stall timer.
  assert(usce_pa_signal(receiver, timedPcm(0, 2300001, "", 2).c_str()) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 480);
  const auto sendTimed = [&](void *audio, int sequence, int64_t stamp, int epoch = 1) {
    assert(usce_pa_signal(audio, timedPcm(sequence, stamp, "", epoch).c_str()) == 0);
    const auto count = usce_pa_poll(audio, out, 9600);
    assert(count >= 0);
    return count;
  };
  const auto checkShortRestart = [&](int nextEpoch, int64_t restartPauseUs) {
    auto audio = usce_pa_create("ipc://", "");
    assert(audio);
    usce_pa_set_clock(audio, 3490000);
    for (int i = 0; i < 50; ++i)
      sendTimed(audio, i, 3000000 + i * 10000);
    assert(usce_pa_capture_window(audio, 3490000, out, 2048) == 1);

    const auto restartUs = 3490000 + restartPauseUs;
    usce_pa_set_clock(audio, restartUs);
    // The first packet would have been a sequence-only duplicate before the fix.
    sendTimed(audio, 0, restartUs, nextEpoch);
    assert(usce_pa_capture_window(audio, restartUs, out, 480) == 1);
    assert(usce_pa_capture_window(audio, 3490000, out, 480) != 1);
    for (int i = 1; i < 6; ++i)
      sendTimed(audio, i, restartUs + i * 10000, nextEpoch);
    assert(usce_pa_capture_window(audio, restartUs + 50000, out, 2048) == 1);
    usce_pa_destroy(audio);
  };
  checkShortRestart(2, 10000);  // New epoch even without a stall.
  checkShortRestart(1, 300000); // Same epoch after a stall.

  for (const bool liveDuringStall : {false, true}) {
    auto stalledDelivery = usce_pa_create("ipc://", "");
    assert(stalledDelivery);
    usce_pa_set_clock(stalledDelivery, 8040000);
    uint32_t beforeStall = 0;
    for (int sequence = 0; sequence < 5; ++sequence) {
      assert(usce_pa_signal(stalledDelivery, timedPcm(sequence, 8000000 + sequence * 10000).c_str()) == 0);
      assert(usce_pa_poll_generation(stalledDelivery, out, 9600, &beforeStall) == 480);
    }
    assert(beforeStall != 0);
    usce_pa_set_clock(stalledDelivery, 8340000);
    auto nextSequence = 5;
    if (liveDuringStall) {
      // Older relays can carry the live samples but strip their capture stamps.
      for (; nextSequence < 34; ++nextSequence) {
        assert(usce_pa_signal(stalledDelivery, unstamped(nextSequence).c_str()) == 0);
        assert(usce_pa_poll(stalledDelivery, out, 9600) == 480);
      }
    }
    const auto nextCaptureUs = 8000000 + nextSequence * 10000;
    assert(usce_pa_signal(stalledDelivery, timedPcm(nextSequence, nextCaptureUs).c_str()) == 0);
    uint32_t afterStall = 0;
    assert(usce_pa_poll_generation(stalledDelivery, out, 9600, &afterStall) == 480);
    assert(afterStall == beforeStall);
    assert(usce_pa_capture_window(stalledDelivery, 8040000, out, 2048) == 1);
    assert(usce_pa_capture_window(stalledDelivery, nextCaptureUs, out, 2048) ==
      (liveDuringStall ? 0 : 1));
    usce_pa_destroy(stalledDelivery);
  }

  auto audio = usce_pa_create("ipc://", "");
  assert(audio);
  usce_pa_set_clock(audio, 4000000);
  sendTimed(audio, 5099, 4000000);
  usce_pa_set_clock(audio, 4340000);
  for (int i = 0; i < 5; ++i)
    sendTimed(audio, i, 4300000 + i * 10000, 2);
  assert(usce_pa_capture_window(audio, 4340000, out, 2048) == 1);
  // The delayed old epoch jumps forward in sequence, but not in capture time.
  assert(sendTimed(audio, 5100, 4010000) == 0);
  // Neither can an old timestamp on a forward packet in the current epoch.
  assert(sendTimed(audio, 5100, 4010000, 2) == 0);
  assert(sendTimed(audio, 5, 4350000, 2) == 480);
  assert(sendTimed(audio, 6, 4360000, 2) == 480);
  assert(usce_pa_capture_window(audio, 4360000, out, 2048) == 1);
  assert(usce_pa_capture_window(audio, 4010000, out, 480) != 1);
  usce_pa_set_clock(audio, 6000000);
  assert(sendTimed(audio, 5101, 4020000) == 0); // Earlier than the retention window.
  assert(usce_pa_signal(audio, unstamped(7).c_str()) == 0);
  assert(usce_pa_poll(audio, out, 9600) == 480);
  assert(sendTimed(audio, 8, 0, 2) == 480); // Invalid timing can still use live PCM.
  usce_pa_destroy(audio);

  auto second = usce_pa_create("ipc://", "");
  assert(second);
  assert(usce_pa_signal(receiver, "{\"type\":\"player.assigned\",\"playerId\":\"one\",\"slot\":1}") == 0);
  assert(usce_pa_signal(second, "{\"type\":\"player.assigned\",\"playerId\":\"two\",\"slot\":1}") == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 0);
  assert(usce_pa_capture_window(receiver, 1990000, out, 480) != 1); // A new owner starts without timing history.
  usce_pa_set_clock(second, 2000000);
  const auto firstPcm = timedPcm(1, 1990000, "one");
  const auto secondPcm = timedPcm(1, 1990000, "two");
  assert(usce_pa_signal(receiver, firstPcm.c_str()) == 0);
  assert(usce_pa_signal(second, secondPcm.c_str()) == 0);
  assert(usce_pa_poll(receiver, out, 9600) == 480);
  assert(usce_pa_capture_window(receiver, 1990000, out, 480) == 1);
  assert(usce_pa_poll(second, out, 9600) == 480);
  const auto secondCalibration = std::string("{\"type\":\"audio.calibration.pcm\",\"playerId\":\"two\",\"slot\":1,\"pcm\":\"") + base64(calibrationPacket) + "\"}";
  assert(usce_pa_signal(second, secondCalibration.c_str()) == 0);
  assert(usce_pa_poll(second, out, 9600) == 0); // Leave calibration queued independently.
  // Moving a phone clears its old lane, including queued PCM and sequence state.
  assert(usce_pa_signal(second, "{\"type\":\"player.assigned\",\"playerId\":\"two\",\"slot\":0}") == 0);
  assert(usce_pa_signal(second, secondPcm.c_str()) == 0);
  assert(usce_pa_poll_calibration(second, out, 9600) == 0);
  assert(usce_pa_poll(second, out, 9600) == 0);
  assert(usce_pa_signal(second, "{\"type\":\"player.assigned\",\"playerId\":\"three\",\"slot\":1}") == 0);
  assert(usce_pa_signal(second, secondPcm.c_str()) == 0);
  assert(usce_pa_poll(second, out, 9600) == 0);
  usce_pa_destroy(second);
  usce_pa_destroy(receiver);
  std::cout << "PCM validation, gaps, stale frames, bounds and sequence wrap passed\n";
}
