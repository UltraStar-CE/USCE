// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once
#include <algorithm>
#include <cstdint>
#include <deque>
#include <nlohmann/json.hpp>

// One assigned microphone. The receiver mutex protects requests and replies.
// Direct IDs are negative so that a relay retry cannot alias an in-flight plan.
class PitchLink {
  using Json = nlohmann::json;
  struct Request {
    Json plan, reply;
    int64_t deadline;
  };
  std::deque<Request> requests;
  int64_t session = -1, nextId = 0;
public:
  void select(int64_t current) {
    if (session != current) { requests.clear(); session = current; }
  }
  bool prepare(Json &plan, int64_t nowUs) {
    if (requests.size() >= 64) return false;
    // Positive result sequence numbers identify acknowledgements. Keep the
    // original reference until delivered, even across a channel close.
    bool result = plan.at("type") == "audio.pitch.result";
    plan["requestId"] = result ? plan.at("seq").get<int64_t>() : --nextId;
    auto end = result ? nowUs : plan.at("targetEndUs").get<int64_t>();
    requests.push_back({plan, nullptr, std::max(nowUs, end) + 100000});
    return true;
  }
  void cancel(int64_t id) {
    const auto it = find(id);
    if (it != requests.end()) requests.erase(it);
  }
  void accept(const Json &msg) {
    if (!msg.is_object()) return;
    if (msg.value("type","") == "audio.pitch.ack") {
      const auto &seq = msg.at("seq");
      if (!seq.is_number_integer() || (seq.is_number_unsigned() && seq.get<uint64_t>() > INT64_MAX)) return;
      const auto id = seq.get<int64_t>();
      if (id > 0) cancel(id);
      return;
    }
    if (msg.value("type","") != "audio.pitch.prepared" ||
        !msg.at("requestId").is_number_integer() || msg.at("requestId") >= 0) return;
    auto it = find(msg.at("requestId").get<int64_t>());
    if (it == requests.end() || !it->reply.is_null()) return;
    const auto &plan = it->plan;
    if (msg.at("beat") != plan.at("beat") || msg.at("targetEndUs") != plan.at("targetEndUs")) return;
    Json reply = {{"type","audio.pitch.prepared"}};
    for (auto key : {"slot","playerId","count","targetEndUs","beat"}) reply[key] = plan.at(key);
    if (plan.contains("recovery")) reply["recovery"] = plan.at("recovery");
    for (auto key : {"valid","aboveHalf"}) {
      if (!msg.at(key).is_boolean()) return;
      reply[key] = msg.at(key);
    }
    auto copy = [&](const char *key, int64_t low, int64_t high) {
      const auto &v = msg.at(key);
      if (!v.is_number_integer() || v < low || v > high) return false;
      reply[key] = v;
      return true;
    };
    if (plan.at("beat") < -128 && (!copy("rms",0,32768) || !copy("choirTone",-1,11))) return;
    if (copy("gate",0,3) && copy("toneAbs",-1,48) && copy("recoverableTone",-1,11) &&
        copy("peak",0,32768) && copy("hash",0,UINT32_MAX) && copy("tail",0,UINT32_MAX) &&
        copy("captureEpoch",1,UINT32_MAX) && copy("endSample",0,UINT32_MAX))
      it->reply = std::move(reply);
  }
  Json poll(int64_t nowUs, bool connected) {
    for (auto it = requests.begin(); it != requests.end(); ++it) {
      if (connected && it->reply.is_null() && nowUs < it->deadline) continue;
      // Only the original game request can be forwarded to the relay.
      Json data = it->reply.is_null() ? std::move(it->plan) : std::move(it->reply);
      data.erase("requestId");
      requests.erase(it);
      return data;
    }
    return nullptr;
  }
private:
  std::deque<Request>::iterator find(int64_t id) {
    return std::find_if(requests.begin(), requests.end(),
      [id](const Request &r) { return r.plan.at("requestId") == id; });
  }
};
