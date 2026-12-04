// Nokcandu Streams: PlayStation Remote Play (PS5 and PS4) through chiaki-ng's library.
// Only this wrapper is visible to Swift; Chiaki's own headers stay inside the target, so their layout
// (which depends on how the library is built) never has to match across the language boundary.
// SPDX-License-Identifier: GPL-3.0-only
#ifndef NOKCANDU_REMOTE_PLAY_H
#define NOKCANDU_REMOTE_PLAY_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Log levels, as Chiaki's (debug 1 … error 16).
typedef void (*nk_ps_log_fn)(void *ctx, int level, const char *line);

/// Sets up the library once (sockets, randomness). Returns 0 on success.
int nk_ps_init(void);

// MARK: Consoles on the network

typedef struct {
    /// 0 unknown, 1 awake, 2 resting.
    int state;
    bool ps5;
    uint16_t request_port;
    char address[64];
    char name[64];
    char id[64];
    char type[32];
    char system_version[32];
    char protocol_version[32];
    char running_app[128];
    char running_title_id[32];
} nk_ps_console;

typedef void (*nk_ps_discovery_fn)(void *ctx, const nk_ps_console *consoles, int count);
typedef struct nk_ps_discovery nk_ps_discovery;

/// Looks for consoles: every half second on each local network's broadcast address, or (with `address`) at that
/// one address only, for a console on another network or one that doesn't answer broadcasts. The callback runs
/// on a background thread with the current list each time it changes.
nk_ps_discovery *nk_ps_discovery_start(const char *address, nk_ps_discovery_fn fn, nk_ps_log_fn log, void *ctx);
void nk_ps_discovery_stop(nk_ps_discovery *d);

/// Wakes a resting console. `regist_key` is the registration key (16 bytes, as stored). Returns 0 when sent.
int nk_ps_wake(const char *address, const uint8_t regist_key[16], bool ps5, nk_ps_log_fn log, void *ctx);

/// Chiaki's protocol target for a console: from its system version (PS4 versions differ), or PS5.
int nk_ps_target(bool ps5, const char *system_version);

// MARK: Registration (once per console)

typedef struct {
    int target;
    bool ps5;
    char nickname[33];
    uint8_t mac[6];
    /// What a stream needs: the registration key and the key Chiaki calls "morning".
    uint8_t regist_key[16];
    uint8_t rp_key[16];
    uint32_t rp_key_type;
    uint32_t console_pin;
    char ap_ssid[49];
    char ap_bssid[33];
    char ap_key[81];
    char ap_name[33];
} nk_ps_registered;

/// 0 registered, 1 failed, 2 cancelled.
typedef void (*nk_ps_regist_fn)(void *ctx, int result, const nk_ps_registered *registered);
typedef struct nk_ps_regist nk_ps_regist;

/// Registers this Mac with a console: `pin` from the console (Settings › System › Remote Play › Link Device),
/// the PSN account ID (8 bytes) of a user on that console, and `console_pin` (the console's login passcode
/// for that user, or 0). `broadcast` sends to the network's broadcast address instead of `address`.
nk_ps_regist *nk_ps_regist_start(const char *address, bool broadcast, int target, const uint8_t account_id[8],
                                 uint32_t pin, uint32_t console_pin, nk_ps_regist_fn fn, nk_ps_log_fn log, void *ctx);
/// Stops (if running) and frees. Call once, after the callback or to cancel.
void nk_ps_regist_free(nk_ps_regist *r);

// MARK: Over the internet (PlayStation Network)

/// A console on a PSN account.
typedef struct {
    bool ps5;
    /// Remote Play is turned on for it (as PSN knows).
    bool remote_play;
    char name[33];
    /// Its device ID (32 bytes, as 64 hexadecimal characters): what connecting over the internet names it by.
    char duid[65];
} nk_ps_psn_device;

/// The PS5s (or PS4s) on a PSN account. `token`: an access token from Sony's sign-in. Blocking (HTTPS to PSN).
/// Returns how many were written to `out`, or -1 if PSN couldn't be asked (the log says why; an expired or
/// refused token is the usual reason).
int nk_ps_psn_devices(const char *token, bool ps5, nk_ps_psn_device *out, int max, nk_ps_log_fn log, void *ctx);

/// A new ID for this Mac as a Remote Play device on PSN (its form: "0000000700410080" and 32 hexadecimal
/// characters). Sony's sign-in is asked with it (`duid=`), and PSN accepts that sign-in's token for Remote Play
/// over the internet only then. `size` ≥ 49. 0 on success.
int nk_ps_psn_client_duid(char *out, size_t size);

/// The way to a console over the internet: PSN introduces the two, then both open a path through their routers.
typedef struct nk_ps_psn nk_ps_psn;

/// Prepares (and connects to PSN's notifications with) a sign-in's access token. NULL if it couldn't.
nk_ps_psn *nk_ps_psn_open(const char *token, nk_ps_log_fn log, void *ctx);
/// Asks PSN for a session with the console (`console_duid`: its device ID from nk_ps_psn_devices; a PS4 may pass
/// NULL), and opens the control path to it. Blocking (seconds). 0 on success; otherwise `error` says why: -2 when
/// PSN and the console answered but no path through the routers opened (a fresh connection with port guessing may
/// get through), -1 for anything else. Then hand it to nk_ps_session_start (nk_ps_connect.psn).
int nk_ps_psn_connect(nk_ps_psn *p, const char *console_duid, bool ps5, char *error, size_t error_size);
/// Before connecting: offer the console many ports to try (chiaki-ng's port guessing), for routers that give each
/// connection a different outside port (double NAT, many mobile hotspots).
void nk_ps_psn_set_port_guessing(nk_ps_psn *p, bool on);

/// What this Mac's side of the internet looks like to PSN, without a console: a PSN session is made, this Mac's
/// outside address is asked for (STUN) and the router asked for a port (UPnP), then it's all undone.
typedef struct {
    /// 0 everything ran; 1 PSN didn't take the sign-in; 2 PSN didn't make a session; 3 this Mac's outside address
    /// couldn't be found.
    int failed_step;
    /// The router answered UPnP (it can open a port for the stream itself).
    bool upnp;
    /// How the router picks outside ports: 0 the same as inside (best), more than 0 that many apart each time
    /// (predictable), -1 not measured.
    int32_t port_increment;
    /// A different, unpredictable outside port each time (the hardest case: port guessing is needed).
    bool random_ports;
    char error[256];
} nk_ps_psn_network;
/// Blocking (several seconds). 0 when every step ran.
int nk_ps_psn_check_network(const char *token, nk_ps_psn_network *out, nk_ps_log_fn log, void *ctx);
/// Stops nk_ps_psn_connect from any thread (it returns soon after, failed). Not after it was given to a session.
void nk_ps_psn_cancel(nk_ps_psn *p);
/// Frees one that wasn't given to a session (ending its PSN session).
void nk_ps_psn_free(nk_ps_psn *p);

// MARK: Streaming

enum {
    NK_PS_CODEC_H264 = 0,
    NK_PS_CODEC_HEVC = 1,
    NK_PS_CODEC_HEVC_HDR = 2,
};

typedef struct {
    const char *address;
    bool ps5;
    uint8_t regist_key[16];
    uint8_t rp_key[16];
    uint8_t account_id[8];
    unsigned width, height, fps, bitrate;
    int codec;
    /// Let the console lower the picture if it can't send what was asked.
    bool auto_downgrade;
    /// Ask for a key frame when error correction fails (quicker recovery, a moment's more data).
    bool idr_on_fec_failure;
    /// Loss the session tolerates before it reports a poor connection (0…1; 0: Chiaki's default).
    double packet_loss_max;
    /// DualSense features: haptics, adaptive triggers, its lights.
    bool dualsense;
    /// Let the console's on-screen keyboard be typed into from the Mac.
    bool keyboard;
    /// Over the internet: a connection from nk_ps_psn_connect (then `address` and the keys aren't used: the console
    /// is registered afresh through PSN each time). nk_ps_session_start takes it, whether or not the session starts.
    nk_ps_psn *psn;
} nk_ps_connect;

enum {
    NK_PS_EVENT_CONNECTED = 1,
    NK_PS_EVENT_LOGIN_PIN_REQUEST,
    NK_PS_EVENT_NICKNAME,
    NK_PS_EVENT_KEYBOARD_OPEN,
    NK_PS_EVENT_KEYBOARD_TEXT,
    NK_PS_EVENT_KEYBOARD_CLOSE,
    NK_PS_EVENT_RUMBLE,
    NK_PS_EVENT_QUIT,
    NK_PS_EVENT_TRIGGER_EFFECTS,
    NK_PS_EVENT_MOTION_RESET,
    NK_PS_EVENT_LIGHT,
    NK_PS_EVENT_PLAYER_INDEX,
    NK_PS_EVENT_HAPTIC_INTENSITY,
    NK_PS_EVENT_TRIGGER_INTENSITY,
    NK_PS_EVENT_FEC_FAILURE,
    NK_PS_EVENT_CANT_DISPLAY,
    /// Over the internet: the stream's own path through the routers is being opened (`finished` false), or is open.
    NK_PS_EVENT_HOLEPUNCH,
};

typedef struct {
    int type;
    /// Rumble (0…255 each), light (r, g, b), player index, intensities (Chiaki's values), FEC failure frame.
    uint8_t left, right, r, g, b, player_index;
    int intensity;
    /// Trigger effects: Sony's raw effect for each trigger (type and 10 bytes), written to a DualSense as they are.
    uint8_t trigger_type_left, trigger_type_right;
    uint8_t trigger_left[10], trigger_right[10];
    /// Quit: whether it was an error, and why; keyboard text; nickname; a login PIN asked again after a wrong one.
    bool quit_error;
    bool pin_incorrect;
    bool cant_display;
    bool finished;
    int32_t fec_frame;
    char text[512];
} nk_ps_event;

typedef struct {
    void *ctx;
    nk_ps_log_fn log;
    /// From the session's threads; copy what's needed before returning.
    void (*event)(void *ctx, const nk_ps_event *event);
    /// A whole frame (Annex B, as the console sent it). Return false if it couldn't be used (a key frame is then asked for).
    bool (*video)(void *ctx, const uint8_t *frame, size_t length, int32_t frames_lost, bool recovered);
    /// Sound: the format once, then Opus packets.
    void (*audio_format)(void *ctx, int channels, int rate, int frame_size);
    void (*audio)(void *ctx, const uint8_t *opus, size_t length);
    /// DualSense haptics: 16-bit stereo PCM at 3000 Hz (left and right actuator).
    void (*haptics)(void *ctx, const int16_t *pcm, size_t frames);
} nk_ps_callbacks;

/// One controller, as the console reads it (a DualSense or DualShock 4).
typedef struct {
    uint32_t buttons;           // NK_PS_BUTTON_* bits
    uint8_t l2, r2;             // 0…255
    int16_t lx, ly, rx, ry;     // y down, as Sony's controllers report
    /// Up to two touches on the touchpad; x 0…1919, y 0…1079 (PS5) or 0…941 (PS4). id < 0: not touching.
    int8_t touch_id[2];
    uint16_t touch_x[2], touch_y[2];
    /// Motion, as SDL reports a DualSense's: gyro in rad/s, acceleration in g (x right, y up, z towards the player).
    /// With `motion` set, the session also works out the controller's orientation from it (as chiaki-ng does).
    bool motion;
    float gyro_x, gyro_y, gyro_z;
    float accel_x, accel_y, accel_z;
} nk_ps_controller;

enum {
    NK_PS_BUTTON_CROSS = 1 << 0, NK_PS_BUTTON_CIRCLE = 1 << 1, NK_PS_BUTTON_SQUARE = 1 << 2, NK_PS_BUTTON_TRIANGLE = 1 << 3,
    NK_PS_BUTTON_LEFT = 1 << 4, NK_PS_BUTTON_RIGHT = 1 << 5, NK_PS_BUTTON_UP = 1 << 6, NK_PS_BUTTON_DOWN = 1 << 7,
    NK_PS_BUTTON_L1 = 1 << 8, NK_PS_BUTTON_R1 = 1 << 9, NK_PS_BUTTON_L3 = 1 << 10, NK_PS_BUTTON_R3 = 1 << 11,
    NK_PS_BUTTON_OPTIONS = 1 << 12, NK_PS_BUTTON_CREATE = 1 << 13, NK_PS_BUTTON_TOUCHPAD = 1 << 14, NK_PS_BUTTON_PS = 1 << 15,
};

typedef struct nk_ps_session nk_ps_session;

/// Starts a session; returns NULL with `error` filled if it couldn't start.
nk_ps_session *nk_ps_session_start(const nk_ps_connect *c, const nk_ps_callbacks *cb, char *error, size_t error_size);
/// Ends the stream (the callbacks may still run until it returns), then frees. Call once.
void nk_ps_session_free(nk_ps_session *s);
/// Asks the session to end without waiting; nk_ps_session_free still has to be called.
void nk_ps_session_stop(nk_ps_session *s);

void nk_ps_set_controller(nk_ps_session *s, const nk_ps_controller *c);
/// Starts the orientation afresh (the console asks for this; also on a new controller).
void nk_ps_reset_motion(nk_ps_session *s);
void nk_ps_request_key_frame(nk_ps_session *s);
void nk_ps_set_login_pin(nk_ps_session *s, const char *pin);
/// The PS button's home screen, without holding PS.
void nk_ps_go_home(nk_ps_session *s);
/// Puts the console to rest (ends the stream).
void nk_ps_sleep(nk_ps_session *s);
void nk_ps_keyboard_text(nk_ps_session *s, const char *text);
void nk_ps_keyboard_accept(nk_ps_session *s);
void nk_ps_keyboard_reject(nk_ps_session *s);

/// Microphone: connect once (the console starts listening), then mute/unmute and send 480-frame chunks of
/// 16-bit stereo PCM at 48 kHz (10 ms each).
void nk_ps_mic_connect(nk_ps_session *s);
void nk_ps_mic_mute(nk_ps_session *s, bool muted);
void nk_ps_mic_pcm(nk_ps_session *s, const int16_t *stereo_48k_480_frames);

/// Measured round trip to the console, in microseconds (0 before it's known).
uint64_t nk_ps_rtt_us(nk_ps_session *s);

// MARK: Self tests (for Nokcandu's test suite)

/// The key exchange: two key pairs agree on a secret, and a given key pair round-trips. 0 when it works.
int nk_ps_selftest_ecdh(void);
/// The library's own version string.
const char *nk_ps_library_version(void);
/// What internet sessions need, built in and working: curl with WebSockets and Mbed TLS, the Mac's root
/// certificates, json-c, the event loop, a PSN client ID. 0 when all is well (`info` gets curl's version).
int nk_ps_selftest_psn(char *info, size_t info_size);
/// An HTTPS request with the internet sessions' curl, trusting the Mac's roots: 0 answered, 1 unreachable (no
/// network), 2 certificate not trusted, 3 another failure (`error` says which).
int nk_ps_selftest_https(const char *url, char *error, size_t error_size);

#ifdef __cplusplus
}
#endif
#endif
