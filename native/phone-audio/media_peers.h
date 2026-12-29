// Media has independent reliable channels and queues, never the PCM socket.
// Only the relay I/O thread owns the peer table. RTC callbacks enqueue bounded
// input on the specific connection that received it.
#pragma once
#include <cstdlib>
#include <map>
#include <set>
#include <deque>
#include <mutex>

namespace {
struct MediaPeer {
  std::shared_ptr<rtc::PeerConnection> pc;
  std::shared_ptr<rtc::DataChannel> dc;
  std::mutex mutex;
  std::deque<std::string> input;
  std::set<std::string> active;
  bool closed = false;
  int attempt;
  std::string prefix;
  Clock::time_point created = Clock::now();
  ~MediaPeer() {
    try {
      if (dc) { dc->resetCallbacks(); dc->close(); }
      if (pc) { pc->resetCallbacks(); pc->close(); }
    } catch (...) {}
  }
};

struct MediaPeers {
  std::map<std::string, std::shared_ptr<MediaPeer>> peers;
  std::string lastServed;
  std::deque<std::string> cancellations;
  bool sealed = true;
  uint64_t serial = 0;

  void drop(const std::shared_ptr<MediaPeer> &p) {
    for (auto &id : p->active) cancellations.push_back(id);
    p->active.clear();
  }

  void signal(const Json &m, const std::shared_ptr<rtc::WebSocket> &socket) {
    auto kind = m.value("type", "");
    if (kind == "media.sealed") {
      sealed = m.value("sealed", true);
      if (sealed) {
        for (auto &entry : peers) drop(entry.second);
        peers.clear();
        lastServed.clear();
      }
      return;
    }
    const auto id = m.value("playerId", "");
    if (id.empty() || sealed) return;
    auto it = peers.find(id);
    const int attempt = m.value("attempt", 0);
    if (kind == "player.left" || kind == "player.disconnected" ||
        kind == "p2p.close" || kind == "p2p.offer") {
      if (it != peers.end()) {
        if (kind == "p2p.close" && attempt != it->second->attempt) return;
        drop(it->second);
        peers.erase(it);
      }
      if (kind != "p2p.offer" || peers.size() >= 32) return;
    } else {
      if (kind == "p2p.ice" && it != peers.end() && it->second->attempt == attempt) {
        auto &c = m.at("candidate");
        it->second->pc->addRemoteCandidate(rtc::Candidate(c.at("candidate").get<std::string>(), c.value("sdpMid", "0")));
      }
      return;
    }
    rtc::Configuration cfg;
    cfg.maxMessageSize = 65536;
    const auto configured = std::getenv("USCE_RAW_AUDIO_ICE");
    const std::string ice = configured && *configured ? configured : "stun:stun.l.google.com:19302";
    if (ice.rfind("stun:", 0) == 0) cfg.iceServers.emplace_back(ice);
    auto peer = std::make_shared<MediaPeer>();
    peer->prefix = "peer:" + std::to_string(++serial) + ":";
    peer->attempt = attempt;
    peer->pc = std::make_shared<rtc::PeerConnection>(cfg);
    std::weak_ptr<MediaPeer> weak = peer;
    auto reply = [weak, ws = std::weak_ptr<rtc::WebSocket>(socket), id, attempt](Json msg) {
      try {
        auto target = ws.lock();
        if (weak.expired() || !target || !target->isOpen()) return;
        msg["protocol"] = 1;
        msg["purpose"] = "media";
        msg["playerId"] = id;
        msg["attempt"] = attempt;
        target->send(msg.dump());
      } catch (...) {}
    };
    peer->pc->onLocalDescription([reply](rtc::Description desc) {
      reply({{"type","p2p.answer"},{"description",{{"type","answer"},{"sdp",std::string(desc)}}}});
    });
    peer->pc->onLocalCandidate([reply](rtc::Candidate c) {
      reply({{"type","p2p.ice"},{"candidate",{{"candidate",std::string(c)},{"sdpMid",c.mid()}}}});
    });
    auto close = [weak] {
      if (auto p = weak.lock()) { std::lock_guard<std::mutex> guard(p->mutex); p->closed = true; }
    };
    peer->pc->onStateChange([close](rtc::PeerConnection::State s) {
      if (s == rtc::PeerConnection::State::Failed || s == rtc::PeerConnection::State::Closed ||
          s == rtc::PeerConnection::State::Disconnected) close();
    });
    peer->pc->onDataChannel([weak,close](std::shared_ptr<rtc::DataChannel> dc) {
      auto p = weak.lock();
      if (!p || dc->label() != "usce-media-v1") { dc->close(); return; }
      {
        std::lock_guard<std::mutex> guard(p->mutex);
        if (p->dc) { dc->close(); return; }
        p->dc = dc;
      }
      dc->onClosed(close);
      dc->onMessage([weak](rtc::message_variant message) {
        auto text = std::get_if<std::string>(&message);
        if (!text || text->size() > 1024) return;
        if (auto p = weak.lock()) {
          std::lock_guard<std::mutex> guard(p->mutex);
          if (p->input.size() < 32) p->input.push_back(std::move(*text));
          else p->closed = true;
        }
      });
    });
    peer->pc->setRemoteDescription(rtc::Description(m.at("description").at("sdp").get<std::string>(), "offer"));
    peers.emplace(id, std::move(peer));
  }

  std::string pollCancellation() {
    Json cancel = {{"type","song.preview.cancel"},{"protocol",1},{"requestId",cancellations.front()}};
    cancellations.pop_front();
    return cancel.dump();
  }

  std::string poll() {
    if (!cancellations.empty()) return pollCancellation();
    // The last sender may have left. Resume by key and visit each peer at most once.
    auto next = peers.upper_bound(lastServed);
    for (auto remaining = peers.size(); remaining > 0; --remaining) {
      if (next == peers.end()) next = peers.begin();
      auto it = next++;
      auto p = it->second;
      std::unique_lock<std::mutex> guard(p->mutex);
      if (p->closed || (!p->dc && Clock::now() - p->created > std::chrono::seconds(15))) {
        guard.unlock();
        drop(p);
        peers.erase(it);
        if (!cancellations.empty()) return pollCancellation();
        continue;
      }
      if (p->input.empty()) continue;
      auto text = std::move(p->input.front());
      p->input.pop_front();
      guard.unlock();
      // An invalid frame must not stop polling the remaining phones.
      auto msg = Json::parse(text, nullptr, false);
      if (!msg.is_object() || !msg["type"].is_string() || !msg["requestId"].is_string()) continue;
      auto type = msg.value("type","");
      auto id = msg.value("requestId","");
      if (id.empty() || id.size() > 64 || id.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-") != std::string::npos) continue;
      auto full = p->prefix + id;
      Json out = {{"protocol",1},{"type",type},{"requestId",full}};
      if (type == "song.preview.request") {
        if (p->active.count(full)) continue;
        if (p->active.size() >= 4) {
          std::unique_lock<std::mutex> lock(p->mutex);
          auto dc = p->dc;
          lock.unlock();
          if (dc && dc->isOpen() && dc->bufferedAmount() <= 256 * 1024) {
            dc->send(Json{{"type","song.preview.error"},{"requestId",id},{"reason","busy"}}.dump());
          }
          continue;
        }
        if (!msg["purpose"].is_string()) continue;
        auto purpose = msg.value("purpose","");
        if (purpose != "song-cover" && purpose != "song-preview" && purpose != "game-audio" && purpose != "song-list") continue;
        out["purpose"] = purpose;
        if (purpose == "song-list") {
          for (auto key : {"offset","limit"})
            if (msg.contains(key) && msg[key].is_number_integer()) out[key] = msg[key];
          if (msg.contains("snapshotId") && msg["snapshotId"].is_string()) out["snapshotId"] = msg["snapshotId"];
        }
        if (msg.contains("formatHint") && msg["formatHint"].is_string())
          out["formatHint"] = msg["formatHint"];
        out["creditEnabled"] = true;
        for (auto key : {"songId","songSeq","rangeStart","rangeEnd"})
          if (msg.contains(key) && msg[key].is_number_integer()) out[key] = msg[key];
        if (purpose == "game-audio" && msg.contains("audioSource")) {
          if (!msg["audioSource"].is_string()) continue;
          out["audioSource"] = msg["audioSource"];
        }
        p->active.insert(full);
      } else if (type == "song.preview.cancel") {
        if (!p->active.erase(full)) continue;
      } else if (type == "song.preview.credit" && p->active.count(full)) {
        const auto &bytes = msg["bytes"];
        if (!bytes.is_number_integer() || bytes <= 0 || bytes > 262144) continue;
        out["bytes"] = bytes;
      } else continue;
      lastServed = it->first;
      return out.dump();
    }
    return {};
  }

  bool send(Json msg) {
    auto full = msg.at("requestId").get<std::string>();
    for (auto &entry : peers) {
      auto p = entry.second;
      if (!p->active.count(full)) continue;
      // Pascal abandons failed transfers before reporting the error. Release
      // the slot even if the notification gets blocked or the channel throws.
      if (msg["type"] == "song.preview.error") p->active.erase(full);
      std::unique_lock<std::mutex> guard(p->mutex);
      auto dc = p->dc;
      guard.unlock();
      if (!dc || !dc->isOpen()) return false;
      if (dc->bufferedAmount() > 256 * 1024) return false;
      msg["requestId"] = full.substr(p->prefix.size());
      dc->send(msg.dump());
      if (msg["type"] == "song.preview.end") p->active.erase(full);
      return true;
    }
    return true; // Already cancelled, never fall back to another player's socket.
  }
};
}
