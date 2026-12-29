#pragma once
#include <stdint.h>
#ifdef _WIN32
#ifdef USCE_PHONE_AUDIO_BUILD
#define USCE_PA __declspec(dllexport)
#else
#define USCE_PA __declspec(dllimport)
#endif
#else
#define USCE_PA __attribute__((visibility("default")))
#endif
#ifdef __cplusplus
extern "C" {
#endif
// ABI v1: opaque context, fixed-width scalars, caller-owned UTF-8 / PCM buffers.
USCE_PA int32_t usce_pa_version(void);
// Anchor direct clock replies to the same monotonic clock used by Pascal scoring.
USCE_PA void usce_pa_set_clock(void *context, int64_t host_time_us);
USCE_PA void *usce_pa_create(const char *relay_url, const char *ice_server);
USCE_PA void usce_pa_destroy(void *context);
// Called on the game thread. Performs signaling, drains fresh mono S16/48k PCM.
USCE_PA int32_t usce_pa_poll(void *context, int16_t *samples, int32_t capacity);
// Like usce_pa_poll, but returns the capture generation when samples are read.
// A generation change indicates a discontinuity in the live capture buffer.
USCE_PA int32_t usce_pa_poll_generation(void *context, int16_t *samples, int32_t capacity,
                                      uint32_t *generation);
// Returns 1 for a complete time-indexed window, 0 for a hole, -1 if unavailable.
USCE_PA int32_t usce_pa_capture_window(void *context, int64_t target_end_us,
                                     int16_t *samples, uint32_t count);
USCE_PA int32_t usce_pa_capture_window_gate(void *context, int64_t target_end_us,
    int16_t *samples, uint32_t count, int32_t *gate);
USCE_PA int32_t usce_pa_poll_gates(void *context, int16_t *samples, int32_t capacity,
    uint32_t *generation, uint8_t *gates);
// Owner-checked reads return -1 on a missing or different relay identity.
USCE_PA int32_t usce_pa_poll_owner(void *context, const char *expected_id, int16_t *samples,
    int32_t capacity, uint32_t *generation, uint8_t *gates);
USCE_PA int32_t usce_pa_capture_window_owner(void *context, const char *expected_id,
    int64_t target_end_us, int16_t *samples, uint32_t count, int32_t *gate);
// Optional owner-checked diagnostics. Read the cursor under the same lock as
// the samples. End is exclusive (wire sample counter, modulo 2^32).
typedef struct usce_pa_cursor {
  uint32_t end_sample, epoch, flags; // FIFO: missing packets, newest bit 0. Timed: snapped to packet end.
} usce_pa_cursor;
USCE_PA int32_t usce_pa_poll_cursor(void *context, const char *expected_id, int16_t *samples,
    int32_t capacity, uint32_t *generation, uint8_t *gates, usce_pa_cursor *cursor);
USCE_PA int32_t usce_pa_window_cursor(void *context, const char *expected_id,
    int64_t target_end_us, int16_t *samples, uint32_t count, int32_t *gate, usce_pa_cursor *cursor);
// Separate digital test input. These samples must never enter singing/scoring.
USCE_PA int32_t usce_pa_poll_calibration(void *context, int16_t *samples, int32_t capacity);
USCE_PA int32_t usce_pa_status(void *context, char *json, int32_t capacity);
// Optional external signaling: create with "ipc://". Bounded queues, no socket.
USCE_PA int32_t usce_pa_signal(void *context, const char *json);
USCE_PA int32_t usce_pa_event(void *context, char *json, int32_t capacity);
USCE_PA int32_t usce_pa_pitch_send(void *context, int64_t session, const char *json);
USCE_PA int32_t usce_pa_pitch_event(void *context, int64_t session, char *json, int32_t capacity);
// Independent text WebSocket for the Pascal relay client. TLS verification is
// enabled by libdatachannel. No room/game logic runs in native callbacks.
USCE_PA int32_t usce_media_signal(void *context, const char *text);
USCE_PA int32_t usce_media_send(void *context, const char *text);
USCE_PA int32_t usce_media_poll(void *context, char *text, int32_t capacity);
USCE_PA void *usce_relay_create(const char *url);
USCE_PA void usce_relay_destroy(void *context);
// 0 connecting, 1 open, 2 closed, 3 failed (including receive overflow).
USCE_PA int32_t usce_relay_state(void *context);
// UTF-8 text <= 1 MiB. 1 accepted, 0 backpressure/not open, -1 invalid/error.
USCE_PA int32_t usce_relay_send(void *context, const char *text);
// Returns bytes, 0 empty, -1 invalid/error, -2 caller buffer too small.
// A short buffer does not consume the message. Text is NUL-terminated.
USCE_PA int32_t usce_relay_receive(void *context, char *text, int32_t capacity);
#ifdef __cplusplus
}
#endif
