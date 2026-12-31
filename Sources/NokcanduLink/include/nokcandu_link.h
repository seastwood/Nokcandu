// SPDX-License-Identifier: GPL-3.0-only
// Nokcandu link protocol, version 1 (docs/link-protocol.md).
//
// How other software connects to the running Nokcandu: a connector (for example the library Tsuki loads) receives
// the remapper's finished controller states, keys and mouse, and sends controller feedback (rumble, triggers,
// lights) back to the real controllers. Plain C, no dependencies. Connectors copy a pinned version of this file
// and of nokcandu_link_client.{h,c}; a new major version gets a new socket name, so old connectors keep working.
//
// Transport
//   1. The connector connects a SOCK_STREAM socket to NKL_SOCKET_NAME in Nokcandu's private folder
//      /tmp/nokcandu-<uid>/ (a 0700 directory owned by the user; refuse anything else).
//   2. It sends NKL_MSG_HELLO. Nokcandu accepts a peer of the same uid, records its process and signer, and replies
//      NKL_MSG_WELCOME with one end of a new SOCK_DGRAM socket pair attached (SCM_RIGHTS), or NKL_MSG_REFUSED.
//   3. Continuous state travels on that datagram socket, one message per datagram, newest wins: devices, pad
//      states and profile state from Nokcandu; feedback from the connector. A full buffer drops the datagram on
//      the sending side; the next state replaces it. Nothing on it needs acknowledging.
//   4. Ordered events that must not be lost (keys, mouse buttons, wheel, relative motion) travel on the stream
//      socket as NKL_MSG_EVENTS. The connector sends NKL_MSG_ROLES on it when what it can take changes.
//   5. Closing the stream socket ends the session. Nokcandu then releases everything the connector held.
//
// Every message starts with nkl_header. Integers are little-endian (both ends run on the same Mac). Readers
// ignore unknown message types and any bytes after the fields they know, so minor versions only append fields.
#ifndef NOKCANDU_LINK_H
#define NOKCANDU_LINK_H
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define NKL_MAGIC 0x4C4B4F4Eu            // "NOKL" in memory order
#define NKL_VERSION_MAJOR 1
#define NKL_VERSION_MINOR 0
#define NKL_SOCKET_NAME "link-1.sock"     // in /tmp/nokcandu-<uid>/; the 1 is the major version
#define NKL_MAX_SLOTS 16
#define NKL_MAX_MESSAGE 2048              // the largest message either side sends, header included
#define NKL_MAX_EVENTS 64                 // events in one NKL_MSG_EVENTS

typedef struct {
    uint32_t magic;          // NKL_MAGIC
    uint16_t major, minor;   // the sender's protocol version
    uint16_t type;           // NKL_MSG_*
    uint16_t flags;          // 0
    uint32_t length;         // bytes after this header
} nkl_header;                // 16 bytes

typedef enum nkl_message_type {
    // Stream socket
    NKL_MSG_HELLO = 1,       // connector → Nokcandu: nkl_hello
    NKL_MSG_WELCOME = 2,     // Nokcandu → connector: nkl_welcome, with the datagram socket attached
    NKL_MSG_REFUSED = 3,     // Nokcandu → connector: nkl_refused, then Nokcandu closes
    NKL_MSG_ROLES = 4,       // connector → Nokcandu: nkl_roles (what it can take changed)
    NKL_MSG_EVENTS = 5,      // Nokcandu → connector: nkl_events
    // Datagram socket
    NKL_MSG_DEVICES = 16,    // Nokcandu → connector: nkl_devices, the whole roster (on change and every second)
    NKL_MSG_PAD = 17,        // Nokcandu → connector: nkl_pad, one slot's state (on change)
    NKL_MSG_PROFILE = 18,    // Nokcandu → connector: nkl_profile (on change and every second)
    NKL_MSG_FEEDBACK = 32,   // connector → Nokcandu: nkl_feedback
} nkl_message_type;

// Roles, named from Nokcandu's side.
typedef enum nkl_role {
    NKL_ROLE_OUTPUT_PADS = 1,     // takes controller states (Tsuki's controller-source/1 is open)
    NKL_ROLE_OUTPUT_KEYS = 2,     // takes keys, mouse buttons, wheel and relative motion (desktop-input/1 is open)
    NKL_ROLE_FEEDBACK = 4,        // sends feedback for the controllers it takes
    NKL_ROLE_INPUT_PADS = 8,      // sends controller states into the remapper (reserved; needs the user's Allow)
} nkl_role;

typedef struct {
    uint32_t roles;               // NKL_ROLE_*
    uint32_t reserved;
    char name[32];                // the connector, UTF-8, NUL-padded ("Tsuki connector")
    char version[16];             // its version ("1.0.0")
    char host[32];                // the app it runs in ("Tsuki"), for display only; never trusted
} nkl_hello;                      // 88 bytes

typedef struct {
    uint16_t major, minor;        // the version Nokcandu speaks on this connection
    uint32_t roles;               // the roles accepted (a subset of the hello's)
    uint32_t slots;               // NKL_MAX_SLOTS
    uint32_t reserved;
} nkl_welcome;                    // 16 bytes

typedef enum nkl_refused_reason { NKL_REFUSED_VERSION = 1, NKL_REFUSED_BLOCKED = 2, NKL_REFUSED_BUSY = 3, NKL_REFUSED_MALFORMED = 4 } nkl_refused_reason;
typedef struct {
    uint32_t reason;              // NKL_REFUSED_*
    char text[64];                // for a log line, UTF-8, NUL-padded
} nkl_refused;                    // 68 bytes

typedef struct {
    uint32_t roles;               // NKL_ROLE_*, all of them (not a change mask)
    uint32_t reserved;
} nkl_roles;                      // 8 bytes

// Controller families: the same values as Tsuki's StreamingControllerV1.family and GameStream's LI_CTYPE_*.
typedef enum nkl_family { NKL_FAMILY_UNKNOWN = 0, NKL_FAMILY_XBOX = 1, NKL_FAMILY_PLAYSTATION = 2, NKL_FAMILY_NINTENDO = 3,
       NKL_FAMILY_STEAM = 4 } nkl_family;
// Controller capabilities: the same values as GameStream's LI_CCAP_*.
typedef enum nkl_capability {
    NKL_CAP_ANALOG_TRIGGERS = 0x01, NKL_CAP_RUMBLE = 0x02, NKL_CAP_TRIGGER_RUMBLE = 0x04, NKL_CAP_TOUCHPAD = 0x08,
    NKL_CAP_ACCEL = 0x10, NKL_CAP_GYRO = 0x20, NKL_CAP_BATTERY = 0x40, NKL_CAP_RGB_LED = 0x80,
    NKL_CAP_DUAL_TOUCHPAD = 0x100,
} nkl_capability;

typedef struct {
    uint8_t slot;                 // player index 0…15; 0 is player one
    uint8_t family;               // NKL_FAMILY_*
    uint16_t capabilities;        // NKL_CAP_*
    uint16_t vendor, product;     // USB/Bluetooth IDs of the real controller, 0 when unknown
    uint32_t reserved;
    char name[48];                // UTF-8, NUL-padded
} nkl_device;                     // 60 bytes

typedef struct {
    uint32_t sequence;            // increases with every roster that differs from the last
    uint32_t count;               // entries used (0…16), in slot order; a slot not listed has no controller
    nkl_device devices[NKL_MAX_SLOTS];
} nkl_devices;                    // 968 bytes

// Buttons: the same bits as GameStream's button flags (Tsuki's StreamingPadV1.buttons).
typedef enum nkl_button {
    NKL_BUTTON_UP = 0x0001, NKL_BUTTON_DOWN = 0x0002, NKL_BUTTON_LEFT = 0x0004, NKL_BUTTON_RIGHT = 0x0008,
    NKL_BUTTON_START = 0x0010, NKL_BUTTON_BACK = 0x0020, NKL_BUTTON_LS = 0x0040, NKL_BUTTON_RS = 0x0080,
    NKL_BUTTON_LB = 0x0100, NKL_BUTTON_RB = 0x0200, NKL_BUTTON_GUIDE = 0x0400,
    NKL_BUTTON_A = 0x1000, NKL_BUTTON_B = 0x2000, NKL_BUTTON_X = 0x4000, NKL_BUTTON_Y = 0x8000,
    NKL_BUTTON_PADDLE1 = 0x10000, NKL_BUTTON_PADDLE2 = 0x20000, NKL_BUTTON_PADDLE3 = 0x40000,
    NKL_BUTTON_PADDLE4 = 0x80000, NKL_BUTTON_TOUCHPAD = 0x100000, NKL_BUTTON_MISC = 0x200000,
} nkl_button;
typedef enum nkl_pad_flag { NKL_PAD_MOTION = 1, NKL_PAD_TOUCH = 2, NKL_PAD_BATTERY = 4 } nkl_pad_flag;   // nkl_pad.flags: which optional fields hold data

typedef struct {
    uint8_t down;                 // 1 while touching
    uint8_t reserved[3];
    float x, y;                   // 0…1 from the top left
    float pressure;               // 0…1, 0 when unknown
} nkl_contact;                    // 16 bytes

typedef struct {
    uint8_t slot;                 // 0…15
    uint8_t flags;                // NKL_PAD_*
    uint8_t battery_state;        // Tsuki's convention: 0 unknown, 1 absent, 2 discharging, 3 charging, 4 plugged in, 5 full
    uint8_t battery_percent;      // 0…100, 255 unknown
    uint32_t sequence;            // increases per state sent for this slot
    uint32_t buttons;             // NKL_BUTTON_*
    uint8_t lt, rt;               // triggers 0…255
    uint16_t reserved;
    int16_t lx, ly, rx, ry;       // sticks −32768…32767, y up (GameStream's convention)
    float accel[3];               // m/s², the controller's x right, y up, z towards the player
    float gyro[3];                // degrees per second, same axes
    nkl_contact touch[2][2];      // [surface][finger]
} nkl_pad;                        // 112 bytes

typedef struct {
    uint32_t sequence;
    int32_t layer;                // the top active layer, 0 = base
    int32_t gyro;                 // −1 not used, 0 off, 1 on
    uint32_t reserved;
    char profile[48];             // the active profile's name, UTF-8, NUL-padded; empty when none
} nkl_profile;                    // 64 bytes

typedef enum nkl_event_kind {
    NKL_EVENT_KEY = 1,            // code = macOS virtual key code (kVK_*, positional, layout independent); x = 1 down, 0 up
    NKL_EVENT_MOUSE_BUTTON = 2,   // code = 1 left, 2 middle, 3 right, 4 back (X1), 5 forward (X2); x = 1 down, 0 up
    NKL_EVENT_MOUSE_MOVE = 3,     // x, y = relative motion in points, y down
    NKL_EVENT_WHEEL = 4,          // y = clicks, + up
    NKL_EVENT_HWHEEL = 5,         // x = clicks, + right
    NKL_EVENT_RELEASE_ALL = 6,    // let go of every key and button this connection pressed
} nkl_event_kind;
typedef struct {
    uint16_t kind;                // NKL_EVENT_*
    uint16_t code;
    int32_t x, y;
} nkl_event;                      // 12 bytes

typedef struct {
    uint32_t count;               // 1…NKL_MAX_EVENTS
    nkl_event events[NKL_MAX_EVENTS];   // only count entries are sent
} nkl_events;

typedef enum nkl_feedback_kind {
    NKL_FEEDBACK_RESET = 0,       // stop all effects on the slot's controller
    NKL_FEEDBACK_RUMBLE = 1,      // low, high = motor strengths 0…65535; duration_ms 0 = until replaced
    NKL_FEEDBACK_TRIGGER_RUMBLE = 2,   // low = left trigger, high = right trigger, 0…65535
    NKL_FEEDBACK_LED = 3,         // data[0…2] = red, green, blue
    NKL_FEEDBACK_TRIGGER_EFFECT = 4,   // data[0…10] left, data[11…21] right: DualSense adaptive-trigger effect bytes
    NKL_FEEDBACK_DEVICE_REPORT = 5,    // data = the game's raw output report for the controller's family, bytes long
} nkl_feedback_kind;
typedef struct {
    uint8_t slot;                 // 0…15
    uint8_t reserved;
    uint16_t kind;                // NKL_FEEDBACK_*
    uint32_t sequence;
    uint16_t low, high;
    uint16_t duration_ms;
    uint16_t bytes;               // used bytes of data
    uint8_t data[256];
} nkl_feedback;                   // 272 bytes

#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 201112L
_Static_assert(sizeof(nkl_header) == 16, "nkl_header layout");
_Static_assert(sizeof(nkl_hello) == 88, "nkl_hello layout");
_Static_assert(sizeof(nkl_welcome) == 16, "nkl_welcome layout");
_Static_assert(sizeof(nkl_refused) == 68, "nkl_refused layout");
_Static_assert(sizeof(nkl_device) == 60, "nkl_device layout");
_Static_assert(sizeof(nkl_devices) == 968, "nkl_devices layout");
_Static_assert(sizeof(nkl_pad) == 112, "nkl_pad layout");
_Static_assert(sizeof(nkl_profile) == 64, "nkl_profile layout");
_Static_assert(sizeof(nkl_event) == 12, "nkl_event layout");
_Static_assert(sizeof(nkl_feedback) == 272, "nkl_feedback layout");
#endif

#ifdef __cplusplus
}
#endif
#endif
