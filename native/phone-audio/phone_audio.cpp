#include "phone_audio.h"
#include "pcm_queue.h"
#include "capture_history.h"
#include "game_clock.h"
#include "pitch_link.h"
#include <rtc/rtc.hpp>
#include <nlohmann/json.hpp>
#include <algorithm>
#include <atomic>
#include <cstring>
#include <memory>
#include <string>

using Json = nlohmann::json;
using Clock = PcmQueue::Clock;
#include "media_peers.h"
using CaptureUpdate = CaptureHistory::Update;
namespace {
std::vector<uint8_t> decodePcm(const std::string &text) {
  static const std::string alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  if (text.size() != 1308) return {};
  std::vector<uint8_t> result;
  uint32_t bits = 0; int available = 0;
  for (char c : text) {
    if (c == '=') break;
    const auto v = alphabet.find(c);
    if (v == std::string::npos) return {};
    bits = (bits << 6) | uint32_t(v); available += 6;
    if (available >= 8) { available -= 8; result.push_back(uint8_t(bits >> available)); }
  }
  return result.size() == 980 ? result : std::vector<uint8_t>{};
}
struct Receiver : std::enable_shared_from_this<Receiver> {
  std::mutex mutex;
  PcmQueue pcm;
  uint32_t pcmEpoch = 0;
  std::unique_ptr<CaptureHistory> captureHistory;
  PcmQueue calibration{true};
  GameClockAnchor gameClock;
  std::deque<Json> incoming, outgoing, externalEvents;
  bool external = false;
  std::shared_ptr<rtc::WebSocket> socket;
  std::shared_ptr<rtc::PeerConnection> peer;
  std::shared_ptr<rtc::DataChannel> channel;
  std::shared_ptr<rtc::DataChannel> pitchChannel;
  PitchLink pitch;
  std::string ice, code, player, error, state = "connecting";
  std::string owner;
  bool assignmentKnown = false;
  int attempt = 0;
  Clock::time_point heartbeat{};
  Clock::time_point previousPoll{};
  double maxPollIntervalMs = 0;
  Clock::time_point lastDirectPacket{}, lastDirectAck{}, lastRelayPacket{};
  Clock::time_point lastDirectPitch{};
  uint32_t directSequence = 0;
  std::atomic<bool> stopped{false};
  std::atomic<uint64_t> generation{0};

  void fail(const std::string &message) { error = message.substr(0, 240); }
  uint64_t droppedEvents = 0;
  static bool isPcm(const Json &m) {
    auto type = m.find("type");
    return type != m.end() && (*type == "audio.pcm" || *type == "audio.calibration.pcm");
  }
  bool enqueue(Json message, bool send = false) {
    std::lock_guard<std::mutex> lock(mutex);
    auto &queue = send ? outgoing : incoming;
    if (queue.size() >= 128) {
      // Preserve ordering around ownership changes. An old PCM packet is
      // expendable, but losing a disconnect would keep the previous mic live.
      auto audio = std::find_if(queue.begin(), queue.end(), isPcm);
      if (audio != queue.end()) {
        queue.erase(audio);
        ++droppedEvents;
      } else if (send || isPcm(message)) {
        ++droppedEvents;
        return false;
      } else {
        // With only control messages left, invalidate the old owner before
        // accepting more signals. A fresh assignment can restore the slot.
        droppedEvents += queue.size();
        queue.clear();
        queue.push_back({{"type", "bridge.disconnected"}});
      }
    }
    queue.push_back(std::move(message));
    return true;
  }
  void send(Json message) {
    message["protocol"] = 1;
    if (external) {
      std::lock_guard<std::mutex> lock(mutex);
      if (externalEvents.size() < 128) externalEvents.push_back(std::move(message));
      return;
    }
    if (socket && socket->isOpen()) socket->send(message.dump());
  }
  void closePeer(bool preserveCapture = false) {
    // Main thread only. Never hold mutex while native callbacks are drained.
    ++generation;
    if (peer) { peer->resetCallbacks(); peer->close(); peer.reset(); }
    std::shared_ptr<rtc::DataChannel> old, oldPitch;
    {
      std::lock_guard<std::mutex> lock(mutex);
      old.swap(channel);
      oldPitch.swap(pitchChannel);
      if (!preserveCapture) pitch.select(-1);
      outgoing.clear();
      lastDirectPacket = {}; lastDirectAck = {}; lastDirectPitch = {};
      // ICE can retry while the same mic is still streaming over the relay.
      // Only a verified slot owner may carry samples across peer attempts.
      if (!preserveCapture || owner.empty()) {
        pcm.reset(); calibration.reset(); captureHistory.reset();
        lastRelayPacket = {};
      }
      if (lastRelayPacket == Clock::time_point{}) state = "waiting for phone";
    }
    if (old) { old->resetCallbacks(); old->close(); }
    if (oldPitch) { oldPitch->resetCallbacks(); oldPitch->close(); }
  }
  bool pushLivePcm(const uint8_t *bytes, size_t size, CaptureUpdate update, uint8_t gate, uint32_t epoch) {
    if (update == CaptureUpdate::superseded) return false;
    if (update == CaptureUpdate::restarted) pcm.reset();
    if (pcm.push(bytes, size, Clock::now(), gate)) {
      pcmEpoch = epoch;
      state = "receiving PCM";
    }
    // A valid duplicate still counts as delivery on its own transport.
    return PcmQueue::validPacket(bytes, size);
  }
  void start(const std::string &url) {
    if (url == "ipc://") { external = true; state = "waiting for bridge"; return; }
    auto weak = weak_from_this();
    rtc::WebSocket::Configuration cfg;
    cfg.maxMessageSize = 128 * 1024;
    socket = std::make_shared<rtc::WebSocket>(cfg);
    socket->onOpen([weak] { if (auto self = weak.lock()) self->enqueue({{"type", "native.open"}}); });
    socket->onClosed([weak] { if (auto self = weak.lock()) self->enqueue({{"type", "native.closed"}}); });
    socket->onError([weak](std::string e) { if (auto self = weak.lock()) self->enqueue({{"type", "native.error"}, {"reason", e}}); });
    socket->onMessage([weak](rtc::message_variant data) {
      try {
        if (auto text = std::get_if<std::string>(&data)) {
          if (text->size() > 128 * 1024) return;
          auto message = Json::parse(*text);
          if (message.is_object()) if (auto self = weak.lock()) self->enqueue(std::move(message));
        }
      } catch (...) { /* Malformed signaling must not escape a native callback. */ }
    });
    socket->open(url);
  }
  void offer(const Json &message) {
    // Slot and player identity come from the authenticated relay, not audio data.
    if (message.value("slot", 0) != 1) return;
    if (assignmentKnown && (owner.empty() || message.value("playerId", "") != owner)) return;
    closePeer(true);
    player = message.at("playerId").get<std::string>();
    attempt = message.value("attempt", 0);
    rtc::Configuration cfg;
    if (!ice.empty()) cfg.iceServers.emplace_back(ice);
    cfg.maxMessageSize = 4096;
    peer = std::make_shared<rtc::PeerConnection>(cfg);
    const auto weak = weak_from_this();
    const auto who = player;
    const auto serial = attempt;
    const auto gen = generation.load();
    peer->onLocalDescription([weak, who, serial](rtc::Description description) {
      if (auto self = weak.lock()) self->enqueue({{"type", "p2p.answer"}, {"playerId", who}, {"attempt", serial},
        {"description", {{"type", description.typeString()}, {"sdp", std::string(description)}}}}, true);
    });
    peer->onLocalCandidate([weak, who, serial](rtc::Candidate candidate) {
      if (auto self = weak.lock()) self->enqueue({{"type", "p2p.ice"}, {"playerId", who}, {"attempt", serial},
        {"candidate", {{"candidate", std::string(candidate)}, {"sdpMid", candidate.mid()}}}}, true);
    });
    peer->onStateChange([weak, gen](rtc::PeerConnection::State s) {
      if (auto self = weak.lock()) {
        if (self->generation != gen) return;
        if (s == rtc::PeerConnection::State::Failed || s == rtc::PeerConnection::State::Closed || s == rtc::PeerConnection::State::Disconnected)
          self->enqueue({{"type", "native.peer_closed"}, {"generation", gen}});
      }
    });
    peer->onDataChannel([weak, gen](std::shared_ptr<rtc::DataChannel> dc) {
      if (dc->label() == "usce-pitch-v1") {
        auto receiver = weak.lock();
        if (!receiver) { dc->close(); return; }
        std::weak_ptr<rtc::DataChannel> source = dc;
        dc->onMessage([weak, source, gen](rtc::message_variant payload) {
          const auto text = std::get_if<std::string>(&payload);
          if (!text || text->size() > 1024) return;
          if (auto self = weak.lock()) {
            std::lock_guard<std::mutex> lock(self->mutex);
            if (self->stopped || self->generation != gen || !self->pitchChannel ||
                self->pitchChannel != source.lock()) return;
            try { self->pitch.accept(Json::parse(*text)); } catch (...) {}
          }
        });
        // Publish only after installing callbacks. Never close while holding
        // the receiver mutex, as the transport can call us synchronously.
        {
          std::lock_guard<std::mutex> lock(receiver->mutex);
          if (!receiver->stopped && receiver->generation == gen && !receiver->pitchChannel) {
            receiver->pitchChannel = dc;
            return;
          }
        }
        dc->resetCallbacks();
        dc->close();
        return;
      }
      if (dc->label() != "usce-pcm-v1") { dc->close(); return; }
      if (auto self = weak.lock()) {
        {
          std::lock_guard<std::mutex> lock(self->mutex);
          if (self->stopped || self->generation != gen || self->channel) { dc->close(); return; }
          self->channel = dc;
        }
        std::weak_ptr<rtc::DataChannel> weakChannel = dc;
        dc->onMessage([weak, weakChannel, gen](rtc::message_variant payload) {
          try {
            // Echo on the receiver thread: excludes game-frame polling from RTT.
            if (auto text = std::get_if<std::string>(&payload)) {
              if (text->size() <= 256) {
                const auto ping = Json::parse(*text);
                if (!ping.is_object()) return;
                if (auto owner = weak.lock()) {
                  Json reply;
                  {
                    std::lock_guard<std::mutex> guard(owner->mutex);
                    if (owner->stopped || owner->generation != gen) return;
                    const auto type = ping.value("type", "");
                    if (type == "latency.ping") reply = ping;
                    else if (type == "clock.sync.ping" && owner->gameClock.ready &&
                             ping.contains("clientSendUs") && ping["clientSendUs"].is_number()) {
                      const double sent = ping["clientSendUs"].get<double>();
                      if (!std::isfinite(sent) || sent < 0 || sent > 9e15) return;
                      const auto received = owner->gameClock.nowUs();
                      reply = {{"type", "clock.sync.pong"}, {"clientSendUs", ping["clientSendUs"]},
                        {"hostReceiveUs", received}, {"hostSendUs", owner->gameClock.nowUs()}};
                    }
                  }
                  if (!reply.is_null()) if (auto ch = weakChannel.lock()) ch->send(reply.dump());
                }
              }
              return;
            }
            if (auto data = std::get_if<rtc::binary>(&payload)) if (auto owner = weak.lock()) {
              std::lock_guard<std::mutex> guard(owner->mutex);
              if (!owner->stopped && owner->generation == gen && data->size() <= 4096) {
                const auto *bytes = reinterpret_cast<const uint8_t *>(data->data());
                if (data->size() >= 4 && bytes[2] == 'C') {
                  owner->calibration.push(bytes, data->size());
                  return;
                }
                const bool stamped = data->size() == CaptureHistory::stampedPcmBytes ||
                  data->size() == CaptureHistory::gatedPcmBytes;
                const auto size = stamped ? CaptureHistory::pcmBytes : data->size();
                auto update = CaptureUpdate::unavailable;
                if (stamped && owner->gameClock.ready) {
                  if (!owner->captureHistory) owner->captureHistory = std::make_unique<CaptureHistory>();
                  update = owner->captureHistory->pushStamped(bytes, data->size(), owner->gameClock.nowUs());
                }
                const auto gate = data->size() == CaptureHistory::gatedPcmBytes
                  ? bytes[CaptureHistory::stampedPcmBytes] : 0;
                if (gate <= static_cast<uint8_t>(CaptureHistory::Gate::recoverable) &&
                    owner->pushLivePcm(bytes, size, update, static_cast<uint8_t>(gate),
                      stamped ? PcmQueue::u32(bytes + CaptureHistory::pcmBytes + 8) : 0)) {
                  owner->lastDirectPacket = Clock::now();
                  owner->directSequence = PcmQueue::u32(bytes + 4);
                }
              }
            }
          } catch (...) {}
        });
      }
    });
    {
      std::lock_guard<std::mutex> lock(mutex);
      state = "negotiating";
    }
    peer->setRemoteDescription(rtc::Description(message.at("description").at("sdp").get<std::string>(), "offer"));
  }
  void setOwner(const std::string &who) {
    assignmentKnown = true;
    if (owner == who) return;
    closePeer();
    owner = who;
    player.clear();
  }
  void process(const Json &m) {
    const auto type = m.value("type", "");
    if (type == "native.open") {
      send({{"type", "host.hello"}, {"maxPlayers", 1}, {"gameVersion", "usce-native-pcm-prototype"},
        {"capabilities", Json::array({"p2pDataChannel", "rawPcmV1", "captureTimestampsV1"})}});
    } else if (type == "room.created" || type == "room.resumed" || type == "bridge.ready") {
      if (!m.contains("displayCode") || !m["displayCode"].is_string()) return;
      code = m["displayCode"].get<std::string>();
      error.clear();
      std::lock_guard<std::mutex> lock(mutex); state = "waiting for phone";
    } else if (type == "player.assigned" || type == "player.joined") {
      const auto who = m.value("playerId", "");
      if (m.value("slot", 0) == 1) setOwner(who);
      else if (who == owner) setOwner("");
    } else if (type == "remote.players.snapshot") {
      std::string who;
      if (m.contains("players") && m["players"].is_array())
        for (const auto &entry : m["players"])
          if (entry.is_object() && entry.value("slot", 0) == 1 && entry.value("connected", true))
            who = entry.value("playerId", "");
      setOwner(who);
    } else if ((type == "audio.pcm" || type == "audio.calibration.pcm") && m.value("slot", 0) == 1) {
      if (assignmentKnown && (owner.empty() || m.value("playerId", "") != owner)) return;
      auto bytes = decodePcm(m.value("pcm", ""));
      if (!bytes.empty()) {
        std::lock_guard<std::mutex> lock(mutex);
        if (type == "audio.calibration.pcm") {
          calibration.push(bytes.data(), bytes.size());
          return;
        }
        const auto stamp = m.find("captureEndHostUs");
        const auto epoch = m.find("captureEpoch");
        const auto field = m.find("micGate");
        const auto gate = field != m.end() && field->is_number_unsigned() &&
            field->get<uint64_t>() <= static_cast<uint8_t>(CaptureHistory::Gate::recoverable)
          ? static_cast<CaptureHistory::Gate>(field->get<uint64_t>()) : CaptureHistory::Gate::unknown;
        auto update = CaptureUpdate::unavailable;
        uint32_t pcmStampEpoch = 0;
        if (gameClock.ready && stamp != m.end() && stamp->is_number_unsigned() &&
            epoch != m.end() && epoch->is_number_unsigned()) {
          const auto endUs = stamp->get<uint64_t>();
          const auto captureEpoch = epoch->get<uint64_t>();
          if (endUs <= 9000000000000000ULL && captureEpoch && captureEpoch <= UINT32_MAX) {
            pcmStampEpoch = static_cast<uint32_t>(captureEpoch);
            if (!captureHistory) captureHistory = std::make_unique<CaptureHistory>();
            update = captureHistory->push(bytes.data(), bytes.size(), static_cast<int64_t>(endUs),
                gameClock.nowUs(), static_cast<uint32_t>(captureEpoch), gate);
          }
        }
        if (pushLivePcm(bytes.data(), bytes.size(), update, static_cast<uint8_t>(gate), pcmStampEpoch)) lastRelayPacket = Clock::now();
      }
    } else if (type == "p2p.offer") {
      offer(m);
    } else if (type == "p2p.ice" && peer && m.value("playerId", "") == player && m.value("attempt", 0) == attempt) {
      const auto &c = m.at("candidate");
      peer->addRemoteCandidate(rtc::Candidate(c.at("candidate").get<std::string>(), c.value("sdpMid", "0")));
    } else if ((type == "player.left" || type == "player.disconnected") && m.value("playerId", "") == owner) {
      setOwner("");
    } else if ((type == "p2p.close" || type == "player.left" || type == "player.disconnected") && m.value("playerId", "") == player) {
      closePeer(type == "p2p.close"); player.clear();
    } else if (type == "native.peer_closed" && m.value("generation", uint64_t(0)) == generation) {
      closePeer(true);
    } else if (type == "native.closed" || type == "native.error" || type == "bridge.disconnected") {
      closePeer();
      owner.clear(); assignmentKnown = true; player.clear();
      { std::lock_guard<std::mutex> lock(mutex); state = "relay disconnected"; }
      fail(m.value("reason", "Restart the prototype to reconnect"));
    } else if (type == "error") fail(m.value("code", "relay error"));
  }
  void tick() {
    const auto now = Clock::now();
    if (previousPoll != Clock::time_point{}) maxPollIntervalMs = std::max(maxPollIntervalMs,
      std::chrono::duration<double, std::milli>(now - previousPoll).count());
    previousPoll = now;
    std::deque<Json> events, signals;
    { std::lock_guard<std::mutex> lock(mutex); events.swap(incoming); signals.swap(outgoing); }
    for (const auto &m : events) {
      try { process(m); } catch (const std::exception &e) { fail(e.what()); }
    }
    for (auto &m : signals) {
      if (m.value("playerId", "") == player && m.value("attempt", 0) == attempt) send(std::move(m));
    }
    if (!external && Clock::now() - heartbeat > std::chrono::seconds(2)) { send({{"type", "host.heartbeat"}}); heartbeat = Clock::now(); }
  }
  void stop() {
    stopped = true;
    if (socket) { socket->resetCallbacks(); socket->close(); socket.reset(); }
    closePeer();
  }
};
using Handle = std::shared_ptr<Receiver>;
std::mutex lifecycleMutex;
size_t contextCount = 0;

// Transport only. Pascal owns protocol, reconnects, room credentials and game
// state. Keep callbacks bounded, and fail the connection rather than silently
// losing roster or control messages if the consumer stops keeping up.
struct RelaySocket : std::enable_shared_from_this<RelaySocket> {
  MediaPeers media;
  static constexpr size_t maxMessage = 1024 * 1024;
  static constexpr size_t maxQueued = 32 * 1024 * 1024;
  std::mutex mutex;
  std::deque<std::string> messages;
  size_t queuedBytes = 0;
  std::atomic<int32_t> state{0};
  std::shared_ptr<rtc::WebSocket> socket;
  void start(const std::string &url) {
    rtc::WebSocket::Configuration config;
    config.maxMessageSize = maxMessage;
    socket = std::make_shared<rtc::WebSocket>(config);
    auto weak = weak_from_this();
    socket->onOpen([weak] { if (auto self = weak.lock()) self->state = 1; });
    socket->onClosed([weak] {
      if (auto self = weak.lock()) {
        int32_t expected = 1;
        if (!self->state.compare_exchange_strong(expected, 2)) {
          expected = 0;
          self->state.compare_exchange_strong(expected, 2);
        }
      }
    });
    socket->onError([weak](std::string) { if (auto self = weak.lock()) self->state = 3; });
    socket->onMessage([weak](rtc::message_variant data) {
      if (auto self = weak.lock()) {
        auto text = std::get_if<std::string>(&data);
        if (!text) return;
        std::lock_guard<std::mutex> lock(self->mutex);
        if (self->state != 1) return;
        if (text->size() > maxMessage || text->find('\0') != std::string::npos ||
            self->messages.size() >= 128 || self->queuedBytes + text->size() > maxQueued) {
          self->state = 3;
          return;
        }
        self->queuedBytes += text->size();
        self->messages.push_back(std::move(*text));
      }
    });
    socket->open(url);
  }
  void stop() { socket->resetCallbacks(); socket->close(); }
};
using RelayHandle = std::shared_ptr<RelaySocket>;
}

void *usce_relay_create(const char *url) {
  if (!url) return nullptr;
  std::lock_guard<std::mutex> lock(lifecycleMutex);
  try {
    size_t size = 0;
    while (size <= 8192 && url[size]) ++size;
    if (size > 8192) return nullptr;
    const std::string address(url, size);
    if (address.rfind("ws://", 0) != 0 && address.rfind("wss://", 0) != 0) return nullptr;
    auto self = std::make_shared<RelaySocket>();
    self->start(address);
    auto handle = new RelayHandle(std::move(self));
    ++contextCount;
    return handle;
  } catch (...) {
    if (!contextCount) try { rtc::Cleanup().wait(); } catch (...) {}
    return nullptr;
  }
}
void usce_relay_destroy(void *context) {
  if (!context) return;
  std::lock_guard<std::mutex> lock(lifecycleMutex);
  auto handle = static_cast<RelayHandle *>(context);
  try { (*handle)->stop(); } catch (...) {}
  delete handle;
  if (--contextCount == 0) try { rtc::Cleanup().wait(); } catch (...) {}
}
int32_t usce_relay_state(void *context) {
  if (!context) return 3;
  return (*static_cast<RelayHandle *>(context))->state;
}
int32_t usce_relay_send(void *context, const char *text) {
  if (!context || !text) return -1;
  try {
    size_t size = 0;
    while (size <= RelaySocket::maxMessage && text[size]) ++size;
    if (!size || size > RelaySocket::maxMessage) return -1;
    const auto &self = *static_cast<RelayHandle *>(context);
    if (self->state != 1 || self->socket->bufferedAmount() > RelaySocket::maxMessage) return 0;
    // Channel::send(false) means accepted but queued, not rejected.
    self->socket->send(std::string(text, size));
    return 1;
  } catch (...) { return -1; }
}
int32_t usce_relay_receive(void *context, char *text, int32_t capacity) {
  if (!context || !text || capacity <= 0) return -1;
  try {
    const auto &self = *static_cast<RelayHandle *>(context);
    std::lock_guard<std::mutex> lock(self->mutex);
    if (self->messages.empty()) return 0;
    const auto &message = self->messages.front();
    if (message.size() + 1 > size_t(capacity)) return -2;
    const auto size = message.size();
    std::memcpy(text, message.c_str(), size + 1);
    self->queuedBytes -= size;
    self->messages.pop_front();
    return int32_t(size);
  } catch (...) { return -1; }
}
int32_t usce_pa_version() { return 1; }
void usce_pa_set_clock(void *p, int64_t host_time_us) {
  if (!p) return;
  const auto &self = *static_cast<Handle *>(p);
  std::lock_guard<std::mutex> lock(self->mutex);
  self->gameClock.set(host_time_us);
}
int32_t usce_pa_signal(void *p, const char *text) {
  if (!p || !text) return -1;
  try {
    size_t length = 0;
    while (length <= 128 * 1024 && text[length]) ++length;
    if (length > 128 * 1024) return -1;
    auto message = Json::parse(text, text + length);
    if (!message.is_object()) return -1;
    return (*static_cast<Handle *>(p))->enqueue(std::move(message)) ? 0 : -1;
  } catch (...) { return -1; }
}
// Called on the same game thread as pollPcm and roster changes.
int32_t usce_pa_pitch_send(void *p, int64_t session, const char *text) {
  if (!p || !text) return 0;
  auto &self = **static_cast<Handle *>(p);
  int64_t id = 0;
  try {
    auto msg = Json::parse(text);
    std::shared_ptr<rtc::DataChannel> ch;
    {
      std::lock_guard<std::mutex> lock(self.mutex);
      ch = self.pitchChannel;
      if (!ch || self.stopped || self.owner.empty() || self.owner != self.player ||
          msg.at("playerId") != self.owner || !self.gameClock.ready ||
          (!msg.contains("recovery") && Clock::now() - self.lastDirectPacket > std::chrono::milliseconds(250)) ||
          !ch->isOpen() || ch->bufferedAmount() > 16384) return 0;
      self.pitch.select(session);
      if (msg.at("type") != "audio.pitch.window" && msg.at("type") != "audio.pitch.result") return 0;
      if (!self.pitch.prepare(msg, self.gameClock.nowUs())) return 0;
      id = msg.at("requestId").get<int64_t>();
      if (id > 0) msg.erase("requestId");
    }
    // libdatachannel returns false for a queued send, not a failed send.
    ch->send(msg.dump());
    return 1;
  } catch (...) {
    std::lock_guard<std::mutex> lock(self.mutex);
    if (id) self.pitch.cancel(id);
    return 0;
  }
}
int32_t usce_pa_pitch_event(void *p, int64_t session, char *buffer, int32_t capacity) {
  if (!p || !buffer || capacity <= 0) return 0;
  try {
    auto &self = **static_cast<Handle *>(p);
    std::lock_guard<std::mutex> lock(self.mutex);
    self.pitch.select(session);
    if (!self.gameClock.ready) return 0;
    auto msg = self.pitch.poll(self.gameClock.nowUs(), self.pitchChannel && self.pitchChannel->isOpen());
    if (msg.is_null() || msg.at("playerId") != self.owner) return 0;
    if (msg.at("type") == "audio.pitch.prepared" && msg.contains("recovery"))
      self.lastDirectPitch = Clock::now();
    const auto text = msg.dump();
    if (text.size() >= size_t(capacity)) return 0;
    std::memcpy(buffer, text.c_str(), text.size()+1);
    return int32_t(text.size());
  } catch (...) { return 0; }
}
int32_t usce_pa_event(void *p, char *buffer, int32_t capacity) {
  if (!p || !buffer || capacity <= 0) return -1;
  try {
    const auto &self = *static_cast<Handle *>(p);
    std::lock_guard<std::mutex> lock(self->mutex);
    if (self->externalEvents.empty()) return 0;
    const auto text = self->externalEvents.front().dump();
    if (text.size() + 1 > size_t(capacity)) return -1;
    std::memcpy(buffer, text.c_str(), text.size() + 1);
    self->externalEvents.pop_front();
    return int32_t(text.size());
  } catch (...) { return -1; }
}
void *usce_pa_create(const char *url, const char *ice) {
  std::lock_guard<std::mutex> lock(lifecycleMutex);
  try {
    if (!url) return nullptr;
    auto self = std::make_shared<Receiver>();
    self->ice = ice ? ice : "";
    self->start(url);
    auto handle = new Handle(std::move(self));
    ++contextCount;
    return handle;
  } catch (...) {
    if (contextCount == 0) try { rtc::Cleanup().wait(); } catch (...) {}
    return nullptr;
  }
}
void usce_pa_destroy(void *p) {
  if (!p) return;
  std::lock_guard<std::mutex> lock(lifecycleMutex);
  auto handle = static_cast<Handle *>(p);
  try { (*handle)->stop(); } catch (...) {}
  delete handle;
  // Wait for the statically linked WebRTC worker threads before unloading DLL.
  if (--contextCount == 0) try { rtc::Cleanup().wait(); } catch (...) {}
}
int32_t usce_pa_poll(void *p, int16_t *samples, int32_t capacity) {
  return usce_pa_poll_generation(p, samples, capacity, nullptr);
}
int32_t usce_pa_poll_generation(void *p, int16_t *samples, int32_t capacity, uint32_t *generation) {
  return usce_pa_poll_gates(p, samples, capacity, generation, nullptr);
}
static int32_t pollPcm(void *p, const char *expected, int16_t *samples, int32_t capacity,
    uint32_t *generation, uint8_t *gates, usce_pa_cursor *cursor = nullptr) {
  if (!p || !samples || capacity <= 0 || capacity > 9600) return -1;
  try {
    const auto &self = *static_cast<Handle *>(p);
    self->tick();
    std::shared_ptr<rtc::DataChannel> channel;
    uint32_t sequence = 0;
    int32_t count;
    {
      std::lock_guard<std::mutex> lock(self->mutex);
      if (expected && (!self->assignmentKnown || self->owner != expected)) return -1;
      count = self->pcm.read(samples, capacity, Clock::now(), gates);
      if (count > 0 && cursor) {
        const auto &q = self->pcm;
        *cursor = {q.readEndSampleCounter, self->pcmEpoch, q.missingPackets >> (q.samples.size() / 480)};
      }
      if (count > 0 && generation) *generation = self->pcm.captureGeneration;
      const auto now = Clock::now();
      if (count > 0 && self->lastDirectPacket != Clock::time_point{} && now - self->lastDirectPacket < std::chrono::milliseconds(250) &&
          now - self->lastDirectAck > std::chrono::milliseconds(100)) {
        channel = self->channel; sequence = self->directSequence; self->lastDirectAck = now;
      }
    }
    try {
      if (channel && channel->isOpen()) {
        rtc::Candidate local, remote;
        const bool selected = self->peer && self->peer->getSelectedCandidatePair(&local, &remote);
        const bool direct = selected && local.type() != rtc::Candidate::Type::Relayed && remote.type() != rtc::Candidate::Type::Relayed;
        channel->send(Json({{"type", "audio.pcm.ack"}, {"sequence", sequence}, {"route", direct ? "direct" : "server"}}).dump());
      }
    } catch (...) { /* A lost acknowledgment must not discard drained audio. */ }
    return count;
  } catch (...) { return -1; }
}
int32_t usce_pa_poll_gates(void *p, int16_t *samples, int32_t capacity, uint32_t *generation, uint8_t *gates) {
  return pollPcm(p, nullptr, samples, capacity, generation, gates);
}
int32_t usce_pa_poll_owner(void *p, const char *expected, int16_t *samples, int32_t capacity,
    uint32_t *generation, uint8_t *gates) {
  if (!expected || !*expected) return -1;
  return pollPcm(p, expected, samples, capacity, generation, gates);
}
int32_t usce_pa_poll_cursor(void *p, const char *expected, int16_t *samples, int32_t capacity,
    uint32_t *generation, uint8_t *gates, usce_pa_cursor *cursor) {
  if (!expected || !*expected || capacity % 480 != 0 || !cursor) return -1;
  return pollPcm(p, expected, samples, capacity, generation, gates, cursor);
}
int32_t usce_pa_capture_window(void *p, int64_t targetEndUs, int16_t *samples, uint32_t count) {
  return usce_pa_capture_window_gate(p, targetEndUs, samples, count, nullptr);
}
static int32_t captureWindow(void *p, const char *expected, int64_t targetEndUs,
    int16_t *samples, uint32_t count, int32_t *gate, usce_pa_cursor *cursor = nullptr) {
  if (!p || targetEndUs <= 0 || targetEndUs > 9000000000000000LL) return -1;
  try {
    const auto &self = *static_cast<Handle *>(p);
    if (expected) self->tick();
    std::lock_guard<std::mutex> lock(self->mutex);
    if (expected && (!self->assignmentKnown || self->owner != expected)) return -1;
    if (!self->captureHistory) return -1;
    CaptureHistory::Gate decision = CaptureHistory::Gate::unknown;
    if (!self->captureHistory->read(targetEndUs, samples, count, gate ? &decision : nullptr, cursor)) return 0;
    if (gate) *gate = static_cast<int32_t>(decision);
    return 1;
  } catch (...) { return -1; }
}
int32_t usce_pa_capture_window_gate(void *p, int64_t targetEndUs, int16_t *samples, uint32_t count, int32_t *gate) {
  return captureWindow(p, nullptr, targetEndUs, samples, count, gate);
}
int32_t usce_pa_capture_window_owner(void *p, const char *expected, int64_t targetEndUs,
    int16_t *samples, uint32_t count, int32_t *gate) {
  if (!expected || !*expected) return -1;
  return captureWindow(p, expected, targetEndUs, samples, count, gate);
}
int32_t usce_pa_window_cursor(void *p, const char *expected, int64_t targetEndUs,
    int16_t *samples, uint32_t count, int32_t *gate, usce_pa_cursor *cursor) {
  if (!expected || !*expected || !cursor) return -1;
  return captureWindow(p, expected, targetEndUs, samples, count, gate, cursor);
}
int32_t usce_pa_poll_calibration(void *p, int16_t *samples, int32_t capacity) {
  if (!p || !samples || capacity <= 0 || capacity > 9600) return -1;
  try {
    const auto &self = *static_cast<Handle *>(p);
    self->tick();
    std::lock_guard<std::mutex> lock(self->mutex);
    return self->calibration.read(samples, capacity);
  } catch (...) { return -1; }
}
int32_t usce_pa_status(void *p, char *buffer, int32_t capacity) {
  if (!p || !buffer || capacity <= 0) return -1;
  try {
    const auto &self = *static_cast<Handle *>(p);
    rtc::Candidate local, remote;
    const bool selected = self->peer && self->peer->getSelectedCandidatePair(&local, &remote);
    const bool directPath = selected && local.type() != rtc::Candidate::Type::Relayed &&
      remote.type() != rtc::Candidate::Type::Relayed;
    std::lock_guard<std::mutex> lock(self->mutex);
    const auto &q = self->pcm;
    const auto now = Clock::now();
    const auto age = q.last == Clock::time_point{} ? -1 : std::chrono::duration_cast<std::chrono::milliseconds>(now - q.last).count();
    const bool recentDirect = self->lastDirectPacket != Clock::time_point{} && now - self->lastDirectPacket < std::chrono::milliseconds(250);
    const bool recentRelay = self->lastRelayPacket != Clock::time_point{} && now - self->lastRelayPacket < std::chrono::milliseconds(250);
    const bool livePitch = self->lastDirectPitch != Clock::time_point{} &&
      now - self->lastDirectPitch < std::chrono::milliseconds(250);
    const char *route = livePitch && directPath ? "direct" : age < 0 || age >= 250 ? "inactive" :
      recentDirect && directPath && !recentRelay ? "direct" : "server";
    auto status = Json({{"code", self->code}, {"state", self->state}, {"error", self->error},
      {"audioRoute", route}, {"droppedEvents", self->droppedEvents},
      {"packets", q.packets}, {"gaps", q.gaps}, {"rejected", q.rejected}, {"droppedSamples", q.dropped},
      {"calibrationPackets", self->calibration.packets},
      {"duplicateOrLatePackets", q.duplicates},
      {"sequence", q.sequence}, {"readEndSampleCounter", q.readEndSampleCounter},
      {"queueMs", q.samples.size() / 48.0}, {"packetAgeMs", age}, {"peak", q.peak},
      {"maxQueueMs", q.maxQueuedMs}, {"maxPacketIntervalMs", q.maxPacketIntervalMs},
      {"maxGamePollIntervalMs", self->maxPollIntervalMs}});
    const auto text = status.dump();
    if (text.size() + 1 > size_t(capacity)) return -1;
    std::memcpy(buffer, text.c_str(), text.size() + 1);
    return int32_t(text.size());
  } catch (...) { return -1; }
}

int32_t usce_media_signal(void *context, const char *text) {
  if (!context || !text) return -1;
  try {
    auto &relay = *static_cast<RelayHandle *>(context);
    relay->media.signal(Json::parse(text), relay->socket);
    return 1;
  } catch (...) { return -1; }
}
int32_t usce_media_send(void *context, const char *text) {
  if (!context || !text) return -1;
  try { return (*static_cast<RelayHandle *>(context))->media.send(Json::parse(text)) ? 1 : 0; }
  catch (...) { return -1; }
}
int32_t usce_media_poll(void *context, char *text, int32_t capacity) {
  if (!context || !text || capacity < 2048) return -1;
  try {
    auto msg = (*static_cast<RelayHandle *>(context))->media.poll();
    if (msg.size() >= size_t(capacity)) return -1;
    std::memcpy(text, msg.c_str(), msg.size() + 1);
    return int32_t(msg.size());
  } catch (...) { return 0; }
}
