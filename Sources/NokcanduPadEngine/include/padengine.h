// Controller remapping engine: physical controller in (buttons, sticks, triggers, gyro), remapped controller,
// keys and mouse out. Plain C with no system dependencies: it runs inside Wine's controller driver process and
// in Nokcandu's tests. Profiles come in as text (see padengine.c, "Profile text").
#ifndef NOKCANDU_PADENGINE_H
#define NOKCANDU_PADENGINE_H
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Inputs 0…20 are SDL2's game controller buttons; then the triggers as buttons, and the sticks' directions.
enum {
    PE_A, PE_B, PE_X, PE_Y, PE_BACK, PE_GUIDE, PE_START, PE_LS, PE_RS, PE_LB, PE_RB,
    PE_UP, PE_DOWN, PE_LEFT, PE_RIGHT, PE_MISC, PE_PADDLE1, PE_PADDLE2, PE_PADDLE3, PE_PADDLE4, PE_TOUCHPAD,
    PE_PAD_BUTTONS,                         // 21
    PE_LT = PE_PAD_BUTTONS, PE_RT, PE_LT_FULL, PE_RT_FULL,
    // A stick's four directions, when the stick is set to work as them ("stick N mode=dirs").
    PE_LS_UP, PE_LS_DOWN, PE_LS_LEFT, PE_LS_RIGHT, PE_RS_UP, PE_RS_DOWN, PE_RS_LEFT, PE_RS_RIGHT,
    // The touchpad's four zones (top left, top right, bottom left, bottom right): touched, and clicked.
    PE_TZ1, PE_TZ2, PE_TZ3, PE_TZ4, PE_TC1, PE_TC2, PE_TC3, PE_TC4,
    // Tilting the controller (gyro controllers).
    PE_TILT_LEFT, PE_TILT_RIGHT, PE_TILT_FWD, PE_TILT_BACK,
    // A trackpad used as four directions, and its outer edge (the host decides when each is held: pe_pad_zone).
    PE_LPAD_UP, PE_LPAD_DOWN, PE_LPAD_LEFT, PE_LPAD_RIGHT, PE_LPAD_EDGE,
    PE_RPAD_UP, PE_RPAD_DOWN, PE_RPAD_LEFT, PE_RPAD_RIGHT, PE_RPAD_EDGE,
    // A quick touch on a trackpad (touch and lift without moving): works like a button, so double taps too.
    PE_LPAD_TAP, PE_RPAD_TAP,
    // A trackpad's zones (up to five, the layout chosen by the host): tapped, and clicked.
    PE_LPAD_ZT1, PE_LPAD_ZT2, PE_LPAD_ZT3, PE_LPAD_ZT4, PE_LPAD_ZT5, PE_LPAD_ZC1, PE_LPAD_ZC2, PE_LPAD_ZC3, PE_LPAD_ZC4, PE_LPAD_ZC5,
    PE_RPAD_ZT1, PE_RPAD_ZT2, PE_RPAD_ZT3, PE_RPAD_ZT4, PE_RPAD_ZT5, PE_RPAD_ZC1, PE_RPAD_ZC2, PE_RPAD_ZC3, PE_RPAD_ZC4, PE_RPAD_ZC5,
    // Steam Controller (2026): the right trackpad's click (it has a right stick of its own), and its touch
    // sensors: Grip Sense on each grip and a thumb on each stick. Held by the host like buttons (pe_button).
    PE_RPAD_CLICK, PE_LGRIP, PE_RGRIP, PE_LS_TOUCH, PE_RS_TOUCH,
    PE_LPG1, PE_LPG2, PE_LPG3, PE_LPG4, PE_RPG1, PE_RPG2, PE_RPG3, PE_RPG4,
    // Headphone motion as a radial menu: the direction the head turns to, clockwise from up (the host holds one
    // at a time: pe_pad_zone).
    PE_HM1, PE_HM2, PE_HM3, PE_HM4, PE_HM5, PE_HM6, PE_HM7, PE_HM8,
    // A stick pushed past its outer ring (the stick's `ring`), held like a button while it's out there.
    PE_LS_RING, PE_RS_RING,
    // More pad zones (radial layouts of six and eight slices), taps then clicks, left pad then right.
    PE_LPAD_ZT6, PE_LPAD_ZT7, PE_LPAD_ZT8, PE_LPAD_ZC6, PE_LPAD_ZC7, PE_LPAD_ZC8,
    PE_RPAD_ZT6, PE_RPAD_ZT7, PE_RPAD_ZT8, PE_RPAD_ZC6, PE_RPAD_ZC7, PE_RPAD_ZC8,
    // A trigger pulled past its middle point (the trigger's `mid`; off unless set), held like a button.
    PE_LT_MID, PE_RT_MID,
    // A quick flick of a stick: out to its edge and back to the centre within a moment, as a tap (up, down,
    // left, right; left stick then right).
    PE_LS_FLICK_UP, PE_LS_FLICK_DOWN, PE_LS_FLICK_LEFT, PE_LS_FLICK_RIGHT,
    PE_RS_FLICK_UP, PE_RS_FLICK_DOWN, PE_RS_FLICK_LEFT, PE_RS_FLICK_RIGHT,
    PE_INPUTS                               // 122
};
// Axes: SDL2's order. Sticks -32768…32767 (y down), triggers 0…32767.
enum { PE_AXIS_LX, PE_AXIS_LY, PE_AXIS_RX, PE_AXIS_RY, PE_AXIS_LT, PE_AXIS_RT, PE_AXES };
enum { PE_MOUSE_LEFT, PE_MOUSE_RIGHT, PE_MOUSE_MIDDLE, PE_MOUSE_BACK, PE_MOUSE_FORWARD, PE_MOUSE_BUTTONS };

typedef struct {
    void *ctx;
    void (*pad_button)(void *ctx, int button, bool down);
    void (*pad_axis)(void *ctx, int axis, int value);
    void (*key)(void *ctx, int mac_keycode, bool down);
    void (*mouse_button)(void *ctx, int button, bool down);
    void (*mouse_move)(void *ctx, int dx, int dy);
    void (*wheel)(void *ctx, int clicks);           // + up, − down
    /// The top active layer (0 = base) or the gyro's on/off changed. gyro: −1 not used, 0 off, 1 on. Optional.
    void (*state)(void *ctx, int layer, int gyro);
    /// A macro types text (UTF-8). Optional.
    void (*text)(void *ctx, const char *utf8);
    /// A radial menu opened, pointed at a slice, or closed: slice −1 nothing yet, −2 closed (its choice, if any, has
    /// been carried out). Menu PE_KEYBOARD_MENU with slice 1: the on-screen keyboard was asked for. Optional.
    void (*menu)(void *ctx, int menu, int slice);
    /// Gyro calibration: 0…1 while it's measuring (keep the controller still), 1 when done, −1 when it was moved
    /// and starts over. Automatic measurements report only their end, and only the first one or a correction
    /// of a degree per second or more. Optional.
    void (*calibration)(void *ctx, float progress);
    /// Scrolling sideways: + right, − left. Optional.
    void (*hwheel)(void *ctx, int clicks);
} pe_sink;

typedef struct pe_engine pe_engine;

/// NULL when the text isn't a profile. Unknown words are skipped, so older engines read newer profiles.
pe_engine *pe_create(const char *profile_text, pe_sink sink);
void pe_destroy(pe_engine *e);
/// Applies binding-only edits in place, preserving unaffected holds. Returns false
/// for other settings or unsupported pulse/simultaneous/macro/toggle transitions;
/// equivalent text is a no-op. Caller must use safe full replacement on false.
bool pe_update_bindings(pe_engine *e, const char *profile_text);
/// Binding edits or compatible stick/gyro tuning, preserving unrelated runtime state.
bool pe_update_profile(pe_engine *e, const char *profile_text);
int pe_active_layer(const pe_engine *e);
/// An input held now (buttons, trackpad zones and directions, stick directions, tilt).
bool pe_input_held(const pe_engine *e, int input);
/// Gyro as a steering wheel: its turn (degrees, right +), full lock and straight range; false when not a wheel.
bool pe_wheel_state(const pe_engine *e, double *angle, double *lock, double *dead);
/// Inputs whose press turned something on that's still on; returns how many were written.
int pe_toggled_inputs(const pe_engine *e, int *out, int max);
int pe_active_gyro(const pe_engine *e);
/// Explicit Gyro off holds pause other motion sources independently of controller gyro output mode.
bool pe_motion_paused(const pe_engine *e);
/// Optional source touch gate. An explicit gyro-off hold still wins.
void pe_gyro_touch(pe_engine *e, bool required, bool touched);
/// Most points a gyro response curve (`curve=` on the gyro line) can have.
#define PE_GYRO_CURVE_MAX 8
/// The latest gyro reading, for showing it live: turning speed (°/s) before filtering, the sensitivity it got,
/// and the speed after steadiness (smoothing and tightening).
void pe_gyro_reading(const pe_engine *e, double *speed, double *sens, double *out);
/// Releases everything the engine is holding down (keys, mouse buttons, controller buttons) and centres the sticks.
void pe_release_all(pe_engine *e, double now);
/// The same for a change of the app in front: everything held or toggled into the old app is let go, but the
/// controller's own state stays as the player left it: a layer switched on with a toggle, and the gyro
/// switched on or off. (They used to reset on every window switch.)
void pe_release_outputs(pe_engine *e, double now);
/// Releases only actions owned by an additional device slot and neutralizes its axes.
void pe_release_device(pe_engine *e, int slot, double now);
/// Releases the primary controller group, preserving configured additional device slots.
void pe_release_main(pe_engine *e, double now);

void pe_button(pe_engine *e, int button, bool down, double now);     // SDL button numbers (0…20)
#define PE_ALL_INPUTS (PE_INPUTS + PE_MAX_DEVICES * PE_DEV_INPUTS)
void pe_axis(pe_engine *e, int axis, int value, double now);
/// Gyro in radians per second, SDL's axes: x pitch (up +), y yaw (left +), z roll.
void pe_gyro(pe_engine *e, float x, float y, float z, double now);
/// Timers (tap/hold, turbo, mouse sticks, flicks). Call by pe_next_deadline, or every few milliseconds.
void pe_tick(pe_engine *e, double now);
/// The next time pe_tick has something to do; 0 when nothing is pending.
double pe_next_deadline(const pe_engine *e);
/// Whether the engine wants gyro data (some binding or setting uses it).
bool pe_uses_gyro(const pe_engine *e);
/// Steering-wheel turn (degrees, right +) from which way is up in the controller's terms (SDL axes).
double pe_wheel_angle(const double up[3]);
enum { PE_KEYBOARD_MENU = 255, PE_RUMBLE_MENU = 254, PE_OVERLAY_MENU = 253, PE_HEAD_CENTER_MENU = 252, PE_HEAD_PRECISE_MENU = 251,
       PE_OVERLAY_SHOW_MENU = 250, PE_OVERLAY_MAPS_HOLD_MENU = 249, PE_OVERLAY_MAPS_TOGGLE_MENU = 248, PE_OVERLAY_STYLE_MENU = 247, PE_OVERLAY_RECENTER_MENU = 246,
       PE_ROUTINE_MENU = 200, PE_ROUTINE_MAX = 32 };   // routines: sink.menu(PE_ROUTINE_MENU + n, 1) on a press of `routine:<n>`   // 3D overlay buttons: show/hide, mappings while held (slice 1 pressed, 0 let go), mappings on/off, next style, recentre   // PE_OVERLAY_MENU: slice 1 pressed, 0 let go   // sink.menu ids: the on-screen keyboard, a rumble
/// The touchpad: finger 0 or 1 touching (or lifted), at x, y 0…1 (y down).
void pe_touch(pe_engine *e, int finger, bool down, float x, float y, double now);
// A trackpad direction, edge, tap or zone input (PE_LPAD_UP…PE_RPAD_ZC5) held or let go.
void pe_pad_zone(pe_engine *e, int input, bool down, double now);
// Whether an input does something in the layers on now (so a host can fall back to the plain input).
bool pe_input_bound(const pe_engine *e, int input);
bool pe_uses_touch(const pe_engine *e);
/// Native touch event visibility in the intercepted Wine SDL path only.
bool pe_touch_passthrough(const pe_engine *e);
/// The accelerometer (any unit; only its direction counts), the gyro's axes: x right, y up out of the face, z towards you.
void pe_accel(pe_engine *e, float x, float y, float z, double now);
bool pe_uses_tilt(const pe_engine *e);
/// Measures the gyro's resting drift now (2 seconds; put the controller down or hold it still).
void pe_calibrate(pe_engine *e, double now);
bool pe_calibration_is_manual(const pe_engine *e);
/// The gyro's resting reading (degrees/s per axis), to carry over when an engine is replaced for the same
/// controller: false while there is none yet. Setting one counts as measured.
bool pe_calibration_get(const pe_engine *e, double bias[3]);
void pe_calibration_set(pe_engine *e, const double bias[3]);
/* Relative pointer motion, y down. Returns true only while a pointer-picked
 * radial menu consumes it; never posts OS events. Zero motion keeps selection. */
bool pe_menu_mouse(pe_engine *e, double dx, double dy);
/// A normalized touch surface selects a mouse-picked menu directly, without moving the game pointer.
bool pe_menu_absolute(pe_engine *e, double x, double y);

// MARK: Extra devices (joysticks, throttles, pedals, wheels, button boxes, a second controller)
// A profile can combine up to PE_MAX_DEVICES more devices (slots 1…4) with the controller. Their buttons, hat and
// axes are inputs like the controller's ("d1b0" button 1, "d1hu" hat up, "d1a2p"/"d1a2n" axis 3 pushed past its
// press point either way), and each axis can also move one of the controller's sticks or triggers, or the mouse.
// Buttons and axes are numbered the way SDL numbers them (sorted by HID usage), so they mean the same thing
// inside Wine and on the Mac. A device marked as a controller ("kind=gamepad") uses SDL's controller numbering;
// "join=1" makes it part of the main controller (anything it doesn't set acts as the controller's own).
enum { PE_MAX_DEVICES = 4, PE_DEV_BUTTONS = 32, PE_DEV_AXES = 8, PE_DEV_INPUTS = PE_DEV_BUTTONS + 4 + 2 * PE_DEV_AXES };
enum { PE_HAT_UP = 1, PE_HAT_RIGHT = 2, PE_HAT_DOWN = 4, PE_HAT_LEFT = 8 };
void pe_dev_button(pe_engine *e, int slot, int button, bool down, double now);
/// The hat's direction bits (PE_HAT_…), like SDL's.
void pe_dev_hat(pe_engine *e, int slot, int bits, double now);
void pe_dev_axis(pe_engine *e, int slot, int axis, int value, double now);     // −32768…32767
/// How many device slots the profile names (the highest slot number), and what each one is.
int pe_device_count(const pe_engine *e);
bool pe_device_info(const pe_engine *e, int slot, int *vendor, int *product, int *nth, bool *gamepad, bool *joined);
/// Whether the profile does something with this part of a device — then a Windows game doesn't also get it from
/// the device itself. kind 0 a button, 1 the hat, 2 an axis.
bool pe_dev_uses(const pe_engine *e, int slot, int kind, int n);

/// Input name ("a", "lb", "ltfull", "d1b3"…) ↔ number; -1 when unknown.
int pe_input_named(const char *name);
const char *pe_input_name(int input);

#ifdef __cplusplus
}
#endif
#endif
