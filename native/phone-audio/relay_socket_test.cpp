#include "phone_audio.h"
#include <rtc/rtc.hpp>
#include <nlohmann/json.hpp>
#include <cassert>
#include <atomic>
#include <chrono>
#include <iostream>
#include <mutex>
#include <thread>

using Json = nlohmann::json;
using Clock = std::chrono::steady_clock;
#include "media_peers.h"

// Invalid input from the first peer must not end the pass before
// another connected phone gets its turn.
static void testMalformedMedia() {
  MediaPeers media;
  auto bad = media.peers["a"] = std::make_shared<MediaPeer>();
  auto good = media.peers["b"] = std::make_shared<MediaPeer>();
  bad->active.insert("x");
  for (auto text : {"{", "[]", R"({"type":3})",
                    R"({"type":"song.preview.credit","requestId":"x"})",
                    R"({"type":"song.preview.credit","requestId":"x","bytes":1.5})",
                    R"({"type":"song.preview.credit","requestId":"x","bytes":4294967297})"}) {
    bad->input.push_back(text);
    good->active.insert("y");
    good->input.emplace_back(R"({"type":"song.preview.cancel","requestId":"y"})");
    assert(Json::parse(media.poll()).at("requestId") == "y");
  }
}

static const char mediaCredit[] = R"({"type":"song.preview.credit","requestId":"x","bytes":1})";

static std::shared_ptr<MediaPeer> readyPeer(MediaPeers &media, const std::string &id) {
  auto p = media.peers[id] = std::make_shared<MediaPeer>();
  p->prefix = "peer:" + id + ":";
  p->active.insert(p->prefix + "x");
  p->input.emplace_back(mediaCredit);
  return p;
}

static void testMediaRoundRobin() {
  MediaPeers media;
  for (auto id : {"a", "b", "c"}) readyPeer(media, id);
  // Refill immediately so all three phones are ready at every poll.
  for (int round = 0; round < 32; ++round) {
    for (auto id : {"a", "b", "c"}) {
      auto p = media.peers.at(id);
      auto msg = Json::parse(media.poll());
      assert(msg.at("type") == "song.preview.credit");
      assert(msg.at("requestId") == p->prefix + "x");
      p->input.emplace_back(mediaCredit);
    }
  }
}

static void testMediaPeerChanges() {
  MediaPeers media;
  media.signal({{"type","media.sealed"},{"sealed",false}}, nullptr);
  auto a = readyPeer(media, "a");
  readyPeer(media, "b");
  readyPeer(media, "d");
  assert(Json::parse(media.poll()).at("requestId") == "peer:a:x");
  a->input.emplace_back(mediaCredit);
  assert(Json::parse(media.poll()).at("requestId") == "peer:b:x");

  // Remove the last sender and insert a new successor before the next poll.
  media.signal({{"type","player.left"},{"playerId","b"}}, nullptr);
  readyPeer(media, "c");
  auto cancel = Json::parse(media.poll());
  assert(cancel.at("type") == "song.preview.cancel" && cancel.at("requestId") == "peer:b:x");
  assert(Json::parse(media.poll()).at("requestId") == "peer:c:x");

  // Skip disconnected and timed-out peers and wrap to the waiting phone.
  auto d = media.peers.at("d");
  d->closed = true;
  auto e = media.peers["e"] = std::make_shared<MediaPeer>();
  e->created -= std::chrono::seconds(16);
  cancel = Json::parse(media.poll());
  assert(cancel.at("type") == "song.preview.cancel" && cancel.at("requestId") == "peer:d:x");
  assert(d->active.empty());
  assert(Json::parse(media.poll()).at("requestId") == "peer:a:x");
  assert(!media.peers.count("d") && !media.peers.count("e"));
  assert(media.poll().empty());
}

// A blocked send must keep retriable frames, but Pascal has already
// discarded the transfer by the time it sends a terminal error.
static void testBlockedMediaError() {
  MediaPeers media;
  auto p = std::make_shared<MediaPeer>();
  media.peers["test"] = p;
  p->active.insert("id");
  for (auto type : {"song.preview.chunk", "song.preview.end", "song.preview.error"}) {
    assert(p->active.count("id"));
    assert(!media.send(Json{{"type", type}, {"requestId", "id"}}));
  }
  assert(p->active.empty());
}

template <typename Check> static void waitFor(Check check) {
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
  while (!check()) {
    assert(std::chrono::steady_clock::now() < deadline);
    std::this_thread::sleep_for(std::chrono::milliseconds(5));
  }
}
// A real second WebRTC connection. Only SDP and ICE may cross the echo socket.
static void testMedia(void *relay) {
  using Json = nlohmann::json;
  auto pc = std::make_shared<rtc::PeerConnection>();
  auto dc = pc->createDataChannel("usce-media-v1");
  auto done = std::make_shared<std::atomic<bool>>(false);
  pc->onGatheringStateChange([done](rtc::PeerConnection::GatheringState s) {
    if (s == rtc::PeerConnection::GatheringState::Complete) *done = true;
  });
  waitFor([&] { return *done || pc->gatheringState() == rtc::PeerConnection::GatheringState::Complete; });
  auto offer = Json({{"type","p2p.offer"},{"attempt",1},{"playerId","test"},
                     {"description", {{"sdp", std::string(*pc->localDescription())}}}}).dump();
  assert(usce_media_signal(relay, R"({"type":"media.sealed","sealed":false})") == 1);
  assert(usce_media_signal(relay, offer.c_str()) == 1);
  char buffer[65536];
  waitFor([&] {
    while (usce_relay_receive(relay, buffer, sizeof(buffer)) > 0) {
      auto message = Json::parse(buffer);
      assert(message["purpose"] == "media" && message["playerId"] == "test");
      if (message["type"] == "p2p.answer") {
        pc->setRemoteDescription(rtc::Description(message["description"]["sdp"].get<std::string>(), "answer"));
      } else {
        assert(message["type"] == "p2p.ice");
        auto &c = message["candidate"];
        pc->addRemoteCandidate(rtc::Candidate(c["candidate"].get<std::string>(),c["sdpMid"].get<std::string>()));
      }
    }
    return dc->isOpen();
  });
  auto received = std::make_shared<std::atomic<bool>>(false);
  auto busy = std::make_shared<std::atomic<bool>>(false);
  dc->onMessage([received,busy](rtc::message_variant message) {
    auto packet = Json::parse(std::get<std::string>(message));
    if (packet["type"] == "song.preview.error") {
      assert(packet["requestId"] == "web5" && packet["reason"] == "busy");
      *busy = true;
      return;
    }
    assert(packet["requestId"] == "web1" && packet["data"].get<std::string>().size() == 43692);
    *received = true;
  });
  dc->send(std::string(R"({"type":"control.command","requestId":"web1"})"));
  dc->send(std::string(R"({"type":"song.preview.request","purpose":"song-cover","requestId":"web1","songId":5,"audioPath":"/private"})"));
  dc->send(std::string(R"({"type":"song.preview.credit","requestId":"web1","bytes":131072})"));
  auto poll = [&] {
    waitFor([&] { return usce_media_poll(relay,buffer,sizeof(buffer)) > 0; });
    return Json::parse(buffer);
  };
  auto request = poll();
  assert(request["type"] == "song.preview.request" && !request.contains("audioPath") && request["creditEnabled"] == true);
  assert(request["requestId"] != "web1");
  auto credit = poll();
  assert(credit["requestId"] == request["requestId"] && credit["bytes"] == 131072);
  auto chunk = Json({{"type","song.preview.chunk"},{"requestId",request["requestId"]},{"data",std::string(43692,'A')}}).dump();
  assert(usce_media_send(relay, chunk.c_str()) == 1);
  waitFor([&] { return received->load(); });
  for (int i = 2; i <= 5; ++i) {
    dc->send(Json{{"type","song.preview.request"},{"purpose","song-preview"},
                  {"requestId","web"+std::to_string(i)},{"formatHint","ogg"},{"songId",5}}.dump());
    if (i < 5) {
      auto preview = poll();
      assert(preview["formatHint"] == "ogg");
    }
  }
  waitFor([&] {
    assert(usce_media_poll(relay,buffer,sizeof(buffer)) <= 0);
    return busy->load();
  });
  assert(usce_media_signal(relay, R"({"type":"media.sealed","sealed":true})") == 1);
  for (int i = 0; i < 4; ++i) {
    auto cancel = poll();
    assert(cancel["type"] == "song.preview.cancel");
    if (i == 0) assert(cancel["requestId"] == request["requestId"]);
  }
  dc->close();
  pc->close();
}

int main(int argc, char **argv) {
  assert(!usce_relay_create(nullptr));
  assert(!usce_relay_create("https://example.invalid/"));
  assert(usce_relay_state(nullptr) == 3);
  assert(usce_relay_send(nullptr, "{}") == -1);
  assert(usce_relay_receive(nullptr, nullptr, 0) == -1);
  rtc::WebSocketServer::Configuration config;
  config.port = 0;
  config.bindAddress = "127.0.0.1";
  config.maxMessageSize = 1024 * 1024;
  auto server = std::make_unique<rtc::WebSocketServer>(config);
  std::mutex mutex;
  std::shared_ptr<rtc::WebSocket> peer;
  const bool sessionFixture = argc == 2 && std::string(argv[1]) == "--session-server";
  auto closed = std::make_shared<std::atomic<int>>(0);
  server->onClient([&](std::shared_ptr<rtc::WebSocket> client) {
    std::weak_ptr<rtc::WebSocket> weak = client;
    client->onClosed([closed] { ++*closed; });
    client->onMessage([weak, sessionFixture](rtc::message_variant message) {
      auto socket = weak.lock();
      if (!socket) return;
      if (!sessionFixture) { socket->send(std::move(message)); return; }
      try {
        auto text = std::get_if<std::string>(&message);
        if (!text) return;
        auto request = nlohmann::json::parse(*text);
        const auto type = request.value("type", "");
        if (type == "host.hello") {
          bool captureTimestamps = false;
          for (const auto &capability : request.at("capabilities"))
            if (capability == "captureTimestampsV1") captureTimestamps = true;
          const bool resumed = request.value("roomId", "") == "fixture-room" &&
            request.value("hostToken", "") == "fixture-token";
          socket->send(nlohmann::json({{"type", resumed ? "room.resumed" : "room.created"},
            {"protocol", 1}, {"roomId", "fixture-room"}, {"hostToken", "fixture-token"},
            {"displayCode", "TEST"}, {"captureTimestampsV1", captureTimestamps}}).dump());
          if (!resumed) for (int i = 0; i < 64; ++i)
            socket->send(std::string("{\"type\":\"fixture.work\",\"protocol\":1}"));
        } else if (type == "host.heartbeat") {
          socket->send(std::string("{\"type\":\"ack\",\"protocol\":1,\"accepted\":true}"));
        } else if (type == "host.shutdown") socket->close();
      } catch (...) { socket->close(); }
    });
    std::lock_guard<std::mutex> lock(mutex);
    peer = std::move(client);
  });
  const auto address = "ws://127.0.0.1:" + std::to_string(server->port()) + "/ws/host";
  if (argc == 2 && (std::string(argv[1]) == "--echo-server" || sessionFixture)) {
    // A bounded fixture for exercising the actual Pascal DLL binding.
    std::cout << address << std::endl;
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(20);
    while (*closed < 2 && std::chrono::steady_clock::now() < deadline)
      std::this_thread::sleep_for(std::chrono::milliseconds(5));
    {
      std::lock_guard<std::mutex> lock(mutex);
      if (peer) { peer->resetCallbacks(); peer->close(); peer.reset(); }
    }
    server->stop(); server.reset();
    return 0;
  }
  auto relay = usce_relay_create(address.c_str());
  assert(relay);
  waitFor([&] { return usce_relay_state(relay) == 1; });
  auto audio = usce_pa_create("ipc://", "");
  assert(audio);
  assert(usce_relay_send(relay, "") == -1);
  const std::string text = "{\"type\":\"control.command\",\"text\":\"Grüße 🎤\"}";
  assert(usce_relay_send(relay, text.c_str()) == 1);
  char small[2], buffer[4096];
  waitFor([&] { return usce_relay_receive(relay, small, sizeof(small)) == -2; });
  assert(usce_relay_receive(relay, buffer, sizeof(buffer)) == int32_t(text.size()));
  assert(std::string(buffer) == text);
  assert(usce_relay_receive(relay, buffer, sizeof(buffer)) == 0);
  assert(usce_relay_send(relay, std::string(1024 * 1024 + 1, 'x').c_str()) == -1);
  std::shared_ptr<rtc::WebSocket> sender;
  waitFor([&] {
    std::lock_guard<std::mutex> lock(mutex);
    sender = peer;
    return sender && sender->isOpen();
  });
  testMalformedMedia();
  testMediaRoundRobin();
  testMediaPeerChanges();
  testBlockedMediaError();
  testMedia(relay);
  // No silent loss when a stopped Pascal consumer fills its receive queue.
  for (int i = 0; i < 129; ++i) sender->send(std::string("{}"));
  waitFor([&] { return usce_relay_state(relay) == 3; });
  usce_relay_destroy(relay);
  // Destroying the relay must not tear down the active microphone library.
  assert(usce_pa_status(audio, buffer, sizeof(buffer)) > 0);
  sender->resetCallbacks(); sender->close(); sender.reset();
  {
    std::lock_guard<std::mutex> lock(mutex);
    peer.reset();
  }
  // Unix symbol interposition can make the executable and DLL share RTC's
  // global lifetime. Release the fixture before the final native Cleanup wait.
  server->stop(); server.reset();
  usce_pa_destroy(audio);
  std::cout << "Relay loopback, UTF-8, short buffers, bounds, overflow and shared audio lifetime passed\n";
}
