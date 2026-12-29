# Native remote audio runtime

The Pascal relay client and bundled C++ transport run inside USCE. Hosted relay
and web sources live in [usrelay](https://github.com/UltraStar-CE/usrelay).
The game starts no local Node process or HTTP server. The removed JS bridge and
isolated prototype pages are not part of game builds.

## Defaults

Remote connection is Off by default. Enable it in Network settings; the built-in
endpoint is `wss://usdx.at/ws/host`. The game displays a room code for usdx.at.
No server address, environment flag or local runtime setup is needed by players.
`USDX_REMOTE_SERVER` overrides the endpoint for development. The native library
is included in Windows, Linux and Intel/ARM macOS packages.

## Ownership

`URemoteRelaySocket` supplies bounded TLS-verified WebSocket I/O.
`URemoteRelaySession` owns registration, heartbeats and reconnect/resume.
`URemoteRelayProtocol` adapts and caches public API state and media transfers.
The C ABI has twelve independent PCM receiver contexts; the game thread drains
them into existing capture buffers. Local devices retain their assignments.
Pitch/scoring, player counts, continuous playback and theme rendering stay in
Pascal. No input assignments means zero players; a sparse assignment requires
players through the highest occupied local/remote slot.

P2P/server copies overlap until receiver confirmation and are de-duplicated.
Server/TURN routes remain visible in the web app. Automatic idle calibration uses
an isolated game-issued ladder and reports uncertainty; it replaces the global
baseline for that input and adds manual trim once. Hardware and browser capture
buffers are not measured. See the [API reference](usce-game-bridge-ipc.md).

## Catalog and playback media

The separate ordered WebRTC media channel carries catalog pages, cover
thumbnails, previews and game audio. The relay handles signaling and room
controls. If direct delivery fails, the browser can resume an HTTP range
through the relay. This transport is independent of microphone input.

Every phone admitted to the room, including a Catalog guest without a
microphone slot, can negotiate a media channel. ICE candidates can reveal
the game's LAN address and, when STUN is used, its public IP address to
that phone. Share room access only with people you trust.

Deploy [usrelay #54](https://github.com/UltraStar-CE/usrelay/pull/54) first
for retryable overload responses. Older catalogs fetch three covers at once
and treat relay errors as missing images. The game accepts three background
relay transfers plus two live audio transfers. Direct requests have their
own budget of four per phone and sixteen across the game, including at most
two background transfers per phone and four across the game. This leaves
room for a second phone to browse while the first is loading previews.

Direct game audio and song previews wait for browser credit as long as
the channel stays open. A full playback buffer can pause requests for more
than 30 seconds. Cancellation or disconnect frees the transfer. Blocked
sends, relay transfers using credit, covers and catalog pages still time out
after 30 seconds without progress.

## Building

Requires CMake 3.24+, C++17, OpenSSL development files and Git. CMake pins
libdatachannel and the nlohmann/json archive; dependency notices are staged by
`tools/stage-phone-audio.py`.

```sh
cmake -S native/phone-audio -B build/phone-audio -DCMAKE_BUILD_TYPE=Release
cmake --build build/phone-audio --parallel 3
ctest --test-dir build/phone-audio --output-on-failure
python3 tools/test_native_relay.py
```

Windows packages include `usce-phone-audio.dll` and compiler runtimes. Linux uses
`libusce-phone-audio.so`; macOS builds/signs `libusce-phone-audio.dylib` for each
architecture. OpenSSL is linked statically by default. Existing platform CI
builds/packages the native module and runs the relevant native/Pascal suites.

## Diagnostics and detector experiments

Normal analysis uses 4096 samples/CAMDF. `USCE_AUDIO_WINDOW` and
`USCE_AUDIO_DETECTOR` are developer experiments, not automatic recommendations:
short deep-note windows can cause octave errors. `USCE_AUDIO_DIAGNOSTICS=1` logs
block/window timing, input age, detector time and transport queue/gap/drop data.
`USCE_AUDIO_ALIGNMENT_TRACE=1` records scoring-clock decisions and offsets without
recording microphone samples. Lifetime high-water marks are not per-frame rates.

Direct clock replies use the game's monotonic clock. Network/audio round trips
include their return path and are not compensation values or mouth-to-screen
latency measurements. Remote audio is neither played through speakers nor added
to microphone debug recordings by this integration.

The receiver accepts existing phone singing PCM on both direct and relay routes.
It retains a separate capture-time history when the companion and relay supply
valid timing data. Measure mic delays in player setup to calibrate the assigned
phone against the game's audio playback clock. With a measured offset, scoring
uses the matching capture window as soon as it arrives and waits briefly for late
packets. Apply uses the measured offset with the current slot and companion trims
as its reference. Later trim changes adjust that offset. An unmeasured phone or a
companion without capture timestamps can still use the live PCM path.

Ctrl+M in player setup plays 16 tones over four seconds per attempt. Let the
active mics hear the game speakers, then apply the measurement. Capture
offsets are in memory, keyed by the browser's calibration ID (or the player
ID if unavailable). They survive a song change and a reconnect with the same
ID. Measure again after restarting USCE or changing the audio setup. The
automatic digital check alone does not establish a capture-time offset.

## Comparing phone pitch with the game

After configuring a development checkout, run
`python3 tools/test_phone_pitch_parity.py ../usrelay/public/usce-pitch.mjs`
with the path to the matching companion checkout. Add `--pcm file.s16le` for a
local 48 kHz mono signed 16-bit little-endian fixture of up to 30 seconds.
The benchmark sends identical samples to the Pascal capture buffer and the
browser detector. It requires exact agreement on absolute semitone, validity,
recoverable pitch class, half-level flag and peak. It also checks the two
decisions produced by the phone's 480-sample packet path for known gates.

For live input, use an updated game and relay with the default detector.
Open `/ROOM?view=full&pitchDebug=1` with the actual room code, claim a mic,
start it and sing. The microphone page counts matching and differing windows,
windows it could not locate, and gaps in result sequence numbers. No results
means no comparison. Try both a calibrated and an uncalibrated phone.
Reload without the flag to turn comparison off. Only results for the opted-in
microphone are returned. The game continues scoring the original PCM.

Timed scoring centres an analysis window on the beat, keeping it inside the
note where possible. Short notes and missing packets can reduce 4096 samples
to 2048. Recovery can move the centre by 10 or 20 ms either way. Timed gating
uses complete packets. The uncalibrated FIFO includes partial packets.
The updated native receiver returns the source sample cursor with each
owner-checked read. An older receiver can still score PCM but cannot run this
comparison. The game previews the upcoming timed window using the same note
and tempo calculations as scoring. The phone prepares a decision from the
original capture timestamps and returns it for diagnostics. It never uses the
phone music player's position. The game still selects the final window.

Prepared counts reusable early decisions. Revised counts previews that need
a new calculation after a clock correction or recovery. On time counts exact
replies that reached the game before it reported the result. A missing preview
can still be evaluated after the fact. The final comparison checks the source
cursor, two sample checksums, gate and detector outputs. The checksums never
choose the samples. For FIFO, the phone reproduces the game's read cursor and
inserted silence. This checks parity under the same delivery conditions, not
acoustic alignment. Keep PCM active for unmeasured phones.

If the relay is working but native audio initialization failed, the game
accepts phone CAMDF results at 10 ms intervals. It uses the nearest centre
and chooses the length for the note. Exact detector agreement on shared
samples does not guarantee identical scores when the clocks, chosen samples
or available packets differ. A missing relay library also prevents connection.
