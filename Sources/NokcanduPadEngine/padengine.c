// Controller remapping engine. See padengine.h.
//
// Profile text: one setting per line, words separated by spaces, "key=value" options.
//   nokpad 1
//   gyro out=mouse|lstick|rstick|scroll|off (scroll: scrollrate= ticks per degree; world=1: left/right is turning about gravity) on=1 min=6 max=14 lo=0 hi=75 smooth=4 tight=2 invx=0 invy=0 yaw=yaw|roll|both
//        stickfull=300 stickmin=0.1 cal=auto
//   stick 0|1 mode=pad|mouse|flick|keys|none|drive to=0|1 dz=0.15 outer=0.95 sens=1500 power=1.5 flick360=4000
//        flicktime=0.1 keys=<up>,<down>,<left>,<right> (Mac key codes) invy=0
//   trigger 0|1 mode=pad|none soft=0.3 full=0.95 mid=0.6 (mid: the trigger's middle input; 0 or absent: off)
//   (stick mode=drive: one-stick driving: left and right steer with the left stick, up is the right trigger
//    (throttle), down the left trigger (brake or reverse), each in proportion)
//   bind <layer> <input> press=<outs> tap=<outs> hold=<outs> double=<outs> turbo=<ms> sim=<input> simout=<outs>
//        holdtime=0.2 doubletime=0.22 release=<outs> cycle=<outs>|<outs>… longhold=<outs> longtime=0.8 instant=1
// <outs>: comma-separated: pad:<button> trig:l|r key:<code> mouse:left|right|middle|back|forward wheel:up|down
//         gyro:on|off|toggle layer:hold:<n> layer:toggle:<n> none
//   device <slot 1…4> vendor=<n> product=<n> nth=<n> kind=joystick|gamepad join=0|1
//   axis <slot> <n> mode=off|pad|mouse to=lx|ly|rx|ry|lt|rt|x|y inv=0 half=0 dz=0.05 sens=1500 power=1.5 press=0.5
//        (half: rests at one end, like a pedal or throttle: 0…1)
//   stick/gyro lines with layer=<n>: that layer's own stick or gyro settings (while it's the top layer with them)
//   touch mode=off|mouse|scroll|zones sens=1500 scroll=12
//   tilt angle=30 invx=0 invy=0
//   macro <n> down:<out> up:<out> wait:<ms> text:<hex utf8> …      (outs: macro:<n>)
//   seq <n> in=<input>,<input>… step=0.4 out=<outs>
//   menu <n> stick=0|1|2 s0=<outs> … s7=<outs> (2: mouse direction)
//   gyro … euro=1 mincut=5 beta=0.05 (a One Euro filter: steady when slow, quick when fast)
// Layer 0 is the base. A button with no binding in any active layer stays itself (a controller button).
#include "padengine.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <math.h>
#include <stddef.h>

#define MAX_LAYERS 8
#define MAX_OUTS 6
#define MAX_TIMERS 64
#define KEYS 128
#define PULSE 0.03          // a tap's outputs stay down this long
#define SIM_WINDOW 0.05
#define MAX_MACROS 16
#define MAX_STEPS 48
#define MAX_SEQS 16
#define MAX_MENUS 8

enum { O_NONE, O_PAD, O_TRIG, O_KEY, O_MOUSE, O_WHEEL, O_GYRO_ON, O_GYRO_OFF, O_GYRO_TOGGLE, O_LAYER_HOLD, O_LAYER_TOGGLE,
       O_MACRO, O_MENU, O_KEYBOARD, O_CALIBRATE, O_RUMBLE, O_KEY_TOGGLE, O_MOUSE_TOGGLE, O_PAD_TOGGLE, O_TRIG_TOGGLE, O_OVERLAY, O_HEAD_CENTER, O_HEAD_PRECISE,
       O_HWHEEL, O_LAYER_BASE, O_OVERLAY_SHOW, O_OVERLAY_MAPS_HOLD, O_OVERLAY_MAPS_TOGGLE, O_OVERLAY_STYLE, O_OVERLAY_RECENTER, O_ROUTINE };
#define MAX_CYCLE 4
typedef struct { unsigned char kind; short code; } out_t;
typedef struct { out_t o[MAX_OUTS]; int n; } outs_t;
typedef struct {
    bool set;
    outs_t press, tap, hold, dbl, sim;
    int sim_with;          // -1 none
    double turbo;          // seconds; 0 off
    double hold_time, double_time;
    outs_t release;        // pulsed when the button is let go
    outs_t cyc[MAX_CYCLE]; int ncyc;   // each press does the next of these (in place of press)
    outs_t lhold;          // after a longer hold (long_time), in place of hold
    double long_time;
    bool instant;          // the tap fires the moment it's pressed (a hold or double tap still follows)
} binding_t;

enum { S_PAD, S_MOUSE, S_FLICK, S_KEYS, S_NONE, S_DIRS, S_SCROLL, S_DRIVE };
typedef struct {
    int mode, to;
    double dz, outer, sens, power, flick360, flicktime;
    double anti;           // as a stick: the game's own dead zone to start past (anti-deadzone), 0…0.5
    int keys[4];
    bool invy;
    double xs, ys;               // left/right and up/down speed (1 = as set)
    double ramp, ramptime, edge;   // mouse: speed up the longer it's held at the edge
    bool vscroll;                // four directions: up and down scroll instead (lines a second: sens)
    // Each direction on its own (up, down, left, right); 0 or less: the stick's own.
    bool four;                   // four directions: one at a time (the nearest), not eight ways
    double dact[4];              // four directions: how far pushed before it counts (0…1)
    double dwidth[4];            // four directions: its slice, degrees
    bool dscroll[4];             // four directions: scrolls smoothly (up/down: the wheel, left/right: sideways)
    double dspeed[4], dpower[4]; // mouse, scrolling and scrolling directions: speed at full push, and its curve
    // state
    double x, y;                 // −1…1, y up
    double ramp_t;
    bool flicking; double flick_left, flick_rate, last_angle; bool in_flick;
    int keys_down[4];
    double rest_x, rest_y;
    double ring;                 // pushed this far (0…1) holds its outer-ring input
    bool touchonly;              // moves only while the thumb is on it (sticks that sense touch), else centred
} stick_t;

enum { G_OFF, G_MOUSE, G_LSTICK, G_RSTICK, G_SCROLL, G_WHEEL };
enum { Y_YAW, Y_ROLL, Y_BOTH };

enum { A_OFF, A_PAD, A_MOUSE };
typedef struct {
    int mode, to; bool inv, half, set; double dz, sens, power, press;
    double v;                    // now, shaped (−1…1, or 0…1 for half)
    bool pos, neg;               // past the press point
} dev_axis_t;
typedef struct {
    bool set, gamepad, join; int vendor, product, nth;
    dev_axis_t ax[PE_DEV_AXES];
    int hat;
} device_t;

typedef struct { double at; int kind; int a, b; } timer_t_;
enum { T_RELEASE_OUTS, T_HOLD, T_DOUBLE_WAIT, T_TURBO, T_SIM_WAIT, T_MACRO, T_LONG, T_INPUT_UP };

typedef struct {
    int out, yaw; bool def, invx, invy, autocal, euro;
    double min, max, lo, hi, smooth, tight, stickfull, stickmin, xs, ys, yw, rw, mincut, beta;
    bool world; double scrollrate, wheel, wheeldead;
    int ncurve; double cs[PE_GYRO_CURVE_MAX], cv[PE_GYRO_CURVE_MAX];   // response curve: speed (°/s) → sensitivity
    double stickpow;                                                   // as a stick: the push's curve (1 straight)
} gyro_cfg_t;
enum { MS_DOWN, MS_UP, MS_WAIT, MS_TEXT };
typedef struct { unsigned char kind; out_t o; int ms; char *text; } mstep_t;
typedef struct { mstep_t step[MAX_STEPS]; int n; } macro_t;
typedef struct { out_t o[MAX_STEPS]; int n; } macro_hold_t;
typedef struct { int in[8]; int n; double step; outs_t out; } seq_t;
typedef struct { bool set; int stick, layout; int n; outs_t slice[8]; } menu_t;
enum { TM_OFF, TM_MOUSE, TM_SCROLL, TM_ZONES };

// What a held input is doing (captured at press, so a layer change can't strand a key).
enum { P_IDLE, P_PRESS, P_WAIT_HOLD, P_HOLDING, P_WAIT_DOUBLE, P_DOUBLE, P_SIM_PENDING, P_SIM, P_LATE, P_LONG };
typedef struct {
    int phase;
    const binding_t *b;
    double since;
    outs_t active;              // outputs held down for this input
    bool passthrough;
    bool turbo_off;             // active describes the binding, not an output held during this phase
    const binding_t *rel;       // the binding whose release action fires when it's let go (even passed through)
} press_t;

struct pe_engine {
    char *source_text;
    bool releasing;
    int control_route[7];        // left/right sticks, left/right triggers, gyro, touch, tilt
    int route[PE_PAD_BUTTONS]; bool route_down[PE_PAD_BUTTONS];
    int route_press[PE_PAD_BUTTONS];   // the route a button's press started under, which its release keeps
    // Route tables by layer (0: the profile's); the top active layer with one of its own applies.
    int route_cfg[MAX_LAYERS][PE_PAD_BUTTONS], control_route_cfg[MAX_LAYERS][7]; bool route_has[MAX_LAYERS]; int route_layer;
    pe_sink sink;
    binding_t bind[MAX_LAYERS][PE_ALL_INPUTS];
    bool layer_toggled[MAX_LAYERS];
    int layer_toggle_owner[MAX_LAYERS], gyro_toggle_owner, menu_owner;
    int layer_holds[MAX_LAYERS];
    // When each layer last came on (a held layer when its first hold began, a toggled one when toggled on): the
    // one that came on last is in front, whatever its place in the list (November 28, 2026: a layer toggled on
    // near the end of the list hid every layer before it, so holding one of those did nothing).
    unsigned layer_seq[MAX_LAYERS], layer_clock;
    press_t press[PE_ALL_INPUTS];
    unsigned char cycle_pos[PE_ALL_INPUTS];   // the next of a cycle binding's sets
    bool physical[PE_ALL_INPUTS];
    bool stick_touch_seen[2];    // this stick has reported a thumb on it: "only while touched" can apply
    device_t dev[PE_MAX_DEVICES + 1];    // 1…4
    int ndev;
    // outputs (reference counts)
    int pad_ref[PE_PAD_BUTTONS], trig_ref[2], key_ref[KEYS], mouse_ref[PE_MOUSE_BUTTONS];
    // Of trig_ref, how many come from pulling a trigger (trig_from[output][which trigger]): those follow how far
    // it's pulled instead of being all the way, so a trigger set to a trigger stays a throttle.
    int trig_from[2][2];
    bool key_toggle[KEYS], mouse_toggle[PE_MOUSE_BUTTONS];
    bool pad_toggle[PE_PAD_BUTTONS], trig_toggle[2];
    int pad_toggle_owner[PE_PAD_BUTTONS], trig_toggle_owner[2];
    int current_input, key_toggle_owner[KEYS], mouse_toggle_owner[PE_MOUSE_BUTTONS];
    int axis_out[PE_AXES];
    int raw_axis[PE_AXES];
    stick_t stick[2];
    int trig_mode[2], trig_behavior[2]; double trig_soft[2], trig_full[2], trig_delay[2], trig_distance[2];
    // How a trigger's pull is sent on as a trigger: nothing below adz, all the way from aout, curved by acurve.
    double trig_adz[2], trig_aout[2], trig_acurve[2];
    double trig_mid[2];          // the middle input's point (0: off)
    // Stick flicks: back near the centre since the last flick (ready), out at the edge since `flick_out` (armed).
    bool flk_ready[2], flk_armed[2]; double flk_out[2]; int flk_dir[2];
    bool trig_started[2], trig_fast[2], trig_hair[2], trig_hair_seen[2];
    double trig_at[2], trig_peak[2], trig_bottom[2];
    bool menu_consumed[PE_PAD_BUTTONS];
    // gyro
    int gyro_out, gyro_yaw; bool gyro_default, gyro_toggled; int gyro_on_holds, gyro_off_holds;
    bool gyro_touch_required, gyro_touched;
    double g_min, g_max, g_lo, g_hi, g_smooth, g_tight, g_stickfull, g_stickmin, g_stickpow;
    // A response curve (two or more points, speeds rising): sensitivity at each turning speed, in place of min/max.
    int g_ncurve; double g_cs[PE_GYRO_CURVE_MAX], g_cv[PE_GYRO_CURVE_MAX];
    // The latest reading, for the editor's graph: turning speed before any filtering, the sensitivity it got, and
    // the speed after steadiness.
    double g_last_speed, g_last_sens, g_last_out;
    // Steering wheel: the tilt (degrees) that steers all the way, the tilt ignored at the centre, and which way is up
    // in the controller's terms (the gyro turns it, gravity keeps it true).
    double g_wheel, g_wheeldead, wh_up[3]; bool wh_init;
    bool g_invx, g_invy, g_autocal, uses_gyro;
    double g_xs, g_ys, g_yw, g_rw;     // how much turning (yaw) and tilting (roll) move left and right
    double cal_x, cal_y, cal_z, still_since, last_gyro, cal_last; bool cal_have;
    double smooth_buf[16][2]; int smooth_i;
    double g_rest_x, g_rest_y, gyro_stick_x, gyro_stick_y;
    double last_tick;
    timer_t_ timers[MAX_TIMERS]; int ntimers;
    double m_rest_x, m_rest_y;
    int pulse_owner[MAX_TIMERS];
    outs_t pulse_store[MAX_TIMERS];      // outputs of taps waiting to be released
    int shown_layer, shown_gyro;          // last state reported to sink.state
    // Layers with their own stick or gyro settings, and which layer's apply now.
    stick_t stick_cfg[MAX_LAYERS][2]; bool stick_has[MAX_LAYERS][2]; int stick_layer[2];
    gyro_cfg_t gyro_cfg[MAX_LAYERS]; bool gyro_has[MAX_LAYERS]; int gyro_layer;
    bool g_euro; double g_mincut, g_beta, eu_x[2], eu_dx[2], eu_prev[2]; bool eu_init;
    double scroll_rest, hscroll_rest;
    // touchpad
    int touch_mode; double touch_sens, touch_scroll; bool f_down[2]; double f_x[2], f_y[2]; int touch_zone, touch_click_in;
    // tilt
    bool tilt_on; double tilt_angle, pitch_neutral; bool tilt_invx, tilt_invy, pitch_init;
    bool g_world, world_on, up_init; double g_scrollrate, gscroll_rest, up[3];
    // macros, sequences, radial menus
    int macro_owner[MAX_MACROS];
    macro_t macros[MAX_MACROS]; int macro_pos[MAX_MACROS]; bool macro_run[MAX_MACROS]; macro_hold_t macro_held[MAX_MACROS];
    seq_t seqs[MAX_SEQS]; int hist_in[8]; double hist_t[8]; int nhist;
    menu_t menus[MAX_MENUS]; int menu_open, menu_sel; double menu_vx, menu_vy;
    // calibration: 1 automatic (set down), 2 asked for
    bool cal_manual;
    int cal_mode; double cal_start, cal_sum[3], cal_prev[3], cal_lo[3], cal_hi[3]; int cal_n; bool cal_done; float cal_shown;
    // quiet tracking: a stretch without movement (in the hand or put down), its sum, and its half-second averages
    double q_start, q_last, q_sum[3], q_block_start, q_block[3], q_lo[3], q_hi[3]; int q_n, q_block_n;
    double acc_up[3], acc_at, q_up[3], cal_up[3]; bool acc_init, q_has_up, cal_has_up;
    double q_pending[3]; bool q_pending_set;   // a large quiet-tracking correction waiting for a second stretch to agree
};
static void apply_layers(pe_engine *e);
static void run_macro(pe_engine *e, int n, double now);
static void menu_begin(pe_engine *e, int n);
static void close_menu_without_action(pe_engine *e);
static int menu_pick(const menu_t *menu, double x, double y);
static void menu_end(pe_engine *e);
static void pulse(pe_engine *e, const outs_t *o, double now);

static const char *input_names[PE_INPUTS] = {
    "a", "b", "x", "y", "back", "guide", "start", "ls", "rs", "lb", "rb", "up", "down", "left", "right", "misc",
    "paddle1", "paddle2", "paddle3", "paddle4", "touchpad", "lt", "rt", "ltfull", "rtfull",
    "lsup", "lsdown", "lsleft", "lsright", "rsup", "rsdown", "rsleft", "rsright",
    "tz1", "tz2", "tz3", "tz4", "tc1", "tc2", "tc3", "tc4", "tiltleft", "tiltright", "tiltfwd", "tiltback",
    "lpup", "lpdown", "lpleft", "lpright", "lpedge", "rpup", "rpdown", "rpleft", "rpright", "rpedge", "lptap", "rptap",
    "lpt1", "lpt2", "lpt3", "lpt4", "lpt5", "lpc1", "lpc2", "lpc3", "lpc4", "lpc5",
    "rpt1", "rpt2", "rpt3", "rpt4", "rpt5", "rpc1", "rpc2", "rpc3", "rpc4", "rpc5",
    "rpclick", "lgrip", "rgrip", "lstouch", "rstouch",
    "lpg1", "lpg2", "lpg3", "lpg4", "rpg1", "rpg2", "rpg3", "rpg4",
    "hm1", "hm2", "hm3", "hm4", "hm5", "hm6", "hm7", "hm8",
    "lsring", "rsring",
    "lpt6", "lpt7", "lpt8", "lpc6", "lpc7", "lpc8", "rpt6", "rpt7", "rpt8", "rpc6", "rpc7", "rpc8",
    "ltmid", "rtmid",
    "lsflickup", "lsflickdown", "lsflickleft", "lsflickright", "rsflickup", "rsflickdown", "rsflickleft", "rsflickright"
};
static int dev_in(int slot, int k) { return PE_INPUTS + (slot - 1) * PE_DEV_INPUTS + k; }
enum { K_HAT = PE_DEV_BUTTONS, K_AXIS = PE_DEV_BUTTONS + 4 };
static const char hat_names[4] = { 'u', 'r', 'd', 'l' };
int pe_input_named(const char *n) {
    for (int i = 0; i < PE_INPUTS; i++) if (!strcmp(n, input_names[i])) return i;
    // d<slot>b<n>, d<slot>h<u|r|d|l>, d<slot>a<n><p|n>
    if (n[0] == 'd' && n[1] >= '1' && n[1] <= '0' + PE_MAX_DEVICES && n[2]) {
        int slot = n[1] - '0';
        const char *r = n + 3;
        if (n[2] == 'b') { char *end; long b = strtol(r, &end, 10); if (end != r && !*end && b >= 0 && b < PE_DEV_BUTTONS) return dev_in(slot, (int)b); }
        if (n[2] == 'h' && r[0] && !r[1]) for (int h = 0; h < 4; h++) if (r[0] == hat_names[h]) return dev_in(slot, K_HAT + h);
        if (n[2] == 'a') {
            char *end; long a = strtol(r, &end, 10);
            if (end != r && a >= 0 && a < PE_DEV_AXES && (end[0] == 'p' || end[0] == 'n') && !end[1]) return dev_in(slot, K_AXIS + 2 * (int)a + (end[0] == 'n'));
        }
    }
    return -1;
}
const char *pe_input_name(int i) {
    if (i >= 0 && i < PE_INPUTS) return input_names[i];
    if (i < PE_INPUTS || i >= PE_ALL_INPUTS) return "?";
    static char buf[4][12]; static int turn; char *b = buf[turn++ & 3];
    int slot = (i - PE_INPUTS) / PE_DEV_INPUTS + 1, k = (i - PE_INPUTS) % PE_DEV_INPUTS;
    if (k < K_HAT) snprintf(b, 12, "d%db%d", slot, k);
    else if (k < K_AXIS) snprintf(b, 12, "d%dh%c", slot, hat_names[k - K_HAT]);
    else snprintf(b, 12, "d%da%d%c", slot, (k - K_AXIS) / 2, (k - K_AXIS) % 2 ? 'n' : 'p');
    return b;
}
// Which input of a device an engine input is (slot 0 when it's the controller's own).
static int dev_slot(int in) { return in < PE_INPUTS || in >= PE_ALL_INPUTS ? 0 : (in - PE_INPUTS) / PE_DEV_INPUTS + 1; }
static int dev_key(int in) { return (in - PE_INPUTS) % PE_DEV_INPUTS; }

// MARK: Parsing

static bool parse_out(const char *s, out_t *o) {
    char buf[48]; strncpy(buf, s, sizeof buf - 1); buf[sizeof buf - 1] = 0;
    char *c = strchr(buf, ':');
    char *v = c ? c + 1 : NULL;
    if (c) *c = 0;
    memset(o, 0, sizeof *o);
    if (!strcmp(buf, "none")) { o->kind = O_NONE; return true; }
    if (!strcmp(buf, "keyboard")) { o->kind = O_KEYBOARD; return true; }
    if (!strcmp(buf, "overlay")) { o->kind = O_OVERLAY; return true; }
    if (!strcmp(buf, "overlayshow")) { o->kind = O_OVERLAY_SHOW; return true; }
    if (!strcmp(buf, "overlaymapshold")) { o->kind = O_OVERLAY_MAPS_HOLD; return true; }
    if (!strcmp(buf, "overlaymapstoggle")) { o->kind = O_OVERLAY_MAPS_TOGGLE; return true; }
    if (!strcmp(buf, "overlaystyle")) { o->kind = O_OVERLAY_STYLE; return true; }
    if (!strcmp(buf, "overlayrecenter")) { o->kind = O_OVERLAY_RECENTER; return true; }
    if (!strcmp(buf, "headcenter")) { o->kind = O_HEAD_CENTER; return true; }
    if (!strcmp(buf, "headprecise")) { o->kind = O_HEAD_PRECISE; return true; }
    if (!strcmp(buf, "calibrate")) { o->kind = O_CALIBRATE; return true; }
    if (!strcmp(buf, "rumble")) { o->kind = O_RUMBLE; return true; }
    if (!v) return false;
    if (!strcmp(buf, "macro")) { int n = atoi(v); if (n < 0 || n >= MAX_MACROS) return false; o->kind = O_MACRO; o->code = n; return true; }
    if (!strcmp(buf, "menu")) { int n = atoi(v); if (n < 0 || n >= MAX_MENUS) return false; o->kind = O_MENU; o->code = n; return true; }
    if (!strcmp(buf, "routine")) { int n = atoi(v); if (n < 0 || n >= PE_ROUTINE_MAX) return false; o->kind = O_ROUTINE; o->code = n; return true; }
    if (!strcmp(buf, "pad") || !strcmp(buf, "padtoggle")) { int i = pe_input_named(v); if (i < 0 || i >= PE_PAD_BUTTONS) return false; o->kind = !strcmp(buf, "padtoggle") ? O_PAD_TOGGLE : O_PAD; o->code = i; return true; }
    if (!strcmp(buf, "trig") || !strcmp(buf, "trigtoggle")) { o->kind = !strcmp(buf, "trigtoggle") ? O_TRIG_TOGGLE : O_TRIG; o->code = v[0] == 'r'; return true; }
    if (!strcmp(buf, "keytoggle")) { int k = atoi(v); if (k < 0 || k >= KEYS) return false; o->kind = O_KEY_TOGGLE; o->code = k; return true; }
    if (!strcmp(buf, "key")) { int k = atoi(v); if (k < 0 || k >= KEYS) return false; o->kind = O_KEY; o->code = k; return true; }
    if (!strcmp(buf, "mouse") || !strcmp(buf, "mousetoggle")) {
        static const char *m[] = {"left", "right", "middle", "back", "forward"};
        for (int i = 0; i < PE_MOUSE_BUTTONS; i++) if (!strcmp(v, m[i])) { o->kind = !strcmp(buf, "mousetoggle") ? O_MOUSE_TOGGLE : O_MOUSE; o->code = i; return true; }
        return false;
    }
    if (!strcmp(buf, "wheel")) { o->kind = O_WHEEL; o->code = strcmp(v, "down") ? 1 : -1; return true; }
    if (!strcmp(buf, "hwheel")) { o->kind = O_HWHEEL; o->code = strcmp(v, "left") ? 1 : -1; return true; }
    if (!strcmp(buf, "gyro")) { o->kind = !strcmp(v, "on") ? O_GYRO_ON : !strcmp(v, "off") ? O_GYRO_OFF : O_GYRO_TOGGLE; return true; }
    if (!strcmp(buf, "layer")) {
        // Back to the base layer from however many layers are toggled on (held ones stay while held).
        if (!strcmp(v, "base")) { o->kind = O_LAYER_BASE; o->code = 0; return true; }
        char *c2 = strchr(v, ':'); if (!c2) return false; *c2 = 0;
        int n = atoi(c2 + 1); if (n < 1 || n >= MAX_LAYERS) return false;
        o->kind = !strcmp(v, "toggle") ? O_LAYER_TOGGLE : O_LAYER_HOLD; o->code = n; return true;
    }
    return false;
}
static void parse_outs(const char *s, outs_t *outs) {
    outs->n = 0;
    char buf[256]; strncpy(buf, s, sizeof buf - 1); buf[sizeof buf - 1] = 0;
    char *save, *t = strtok_r(buf, ",", &save);
    while (t && outs->n < MAX_OUTS) { out_t o; if (parse_out(t, &o)) outs->o[outs->n++] = o; t = strtok_r(NULL, ",", &save); }
}
static double opt_d(const char *v, double d) { return v ? atof(v) : d; }
static void save_gyro(const pe_engine *e, gyro_cfg_t *c) {
    *c = (gyro_cfg_t){ e->gyro_out, e->gyro_yaw, e->gyro_default, e->g_invx, e->g_invy, e->g_autocal, e->g_euro,
                       e->g_min, e->g_max, e->g_lo, e->g_hi, e->g_smooth, e->g_tight, e->g_stickfull, e->g_stickmin,
                       e->g_xs, e->g_ys, e->g_yw, e->g_rw, e->g_mincut, e->g_beta, e->g_world, e->g_scrollrate, e->g_wheel, e->g_wheeldead,
                       e->g_ncurve, {0}, {0} };
    memcpy(c->cs, e->g_cs, sizeof c->cs); memcpy(c->cv, e->g_cv, sizeof c->cv);
    c->stickpow = e->g_stickpow;
}
static void load_gyro(pe_engine *e, const gyro_cfg_t *c) {
    e->gyro_out = c->out; e->gyro_yaw = c->yaw; e->gyro_default = c->def; e->g_invx = c->invx; e->g_invy = c->invy;
    e->g_autocal = c->autocal; e->g_euro = c->euro; e->g_min = c->min; e->g_max = c->max; e->g_lo = c->lo; e->g_hi = c->hi;
    e->g_smooth = c->smooth; e->g_tight = c->tight; e->g_stickfull = c->stickfull; e->g_stickmin = c->stickmin;
    e->g_xs = c->xs; e->g_ys = c->ys; e->g_yw = c->yw; e->g_rw = c->rw; e->g_mincut = c->mincut; e->g_beta = c->beta;
    e->g_world = c->world; e->g_scrollrate = c->scrollrate; e->g_wheel = c->wheel; e->g_wheeldead = c->wheeldead;
    e->g_ncurve = c->ncurve; memcpy(e->g_cs, c->cs, sizeof e->g_cs); memcpy(e->g_cv, c->cv, sizeof e->g_cv);
    e->g_stickpow = c->stickpow;
}
/// "0:8,40:10,200:20": speeds (°/s, rising) and the sensitivity at each. Fewer than two valid points: no curve.
static void parse_curve(pe_engine *e, const char *v) {
    e->g_ncurve = 0;
    if (!v) return;
    char buf[256]; strncpy(buf, v, sizeof buf - 1); buf[sizeof buf - 1] = 0;
    char *save, *t = strtok_r(buf, ",", &save);
    while (t && e->g_ncurve < PE_GYRO_CURVE_MAX) {
        double sp, sv;
        if (sscanf(t, "%lf:%lf", &sp, &sv) == 2 && sp >= 0 && sv >= 0 && (e->g_ncurve == 0 || sp > e->g_cs[e->g_ncurve - 1])) {
            e->g_cs[e->g_ncurve] = sp; e->g_cv[e->g_ncurve] = sv; e->g_ncurve++;
        }
        t = strtok_r(NULL, ",", &save);
    }
    if (e->g_ncurve < 2) e->g_ncurve = 0;
}
/// Sensitivity (mouse movement per degree) at a turning speed: the curve if there is one, else the blend from
/// `min` (slow) to `max` (fast).
static double gyro_sens(const pe_engine *e, double mag) {
    if (e->g_ncurve >= 2) {
        if (mag <= e->g_cs[0]) return e->g_cv[0];
        for (int i = 1; i < e->g_ncurve; i++) if (mag <= e->g_cs[i]) {
            double f = (mag - e->g_cs[i - 1]) / (e->g_cs[i] - e->g_cs[i - 1]);
            return e->g_cv[i - 1] + (e->g_cv[i] - e->g_cv[i - 1]) * f;
        }
        return e->g_cv[e->g_ncurve - 1];
    }
    double sens = e->g_min;
    if (e->g_max != e->g_min && e->g_hi > e->g_lo) {
        double f = (mag - e->g_lo) / (e->g_hi - e->g_lo); f = fmax(0, fmin(1, f));
        sens = e->g_min + (e->g_max - e->g_min) * f;
    }
    return sens;
}
static int hexval(char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; }

pe_engine *pe_create(const char *text, pe_sink sink) {
    if (!text || strncmp(text, "nokpad ", 7)) return NULL;
    pe_engine *e = calloc(1, sizeof *e);
    if (!e) return NULL;
    e->sink = sink; e->current_input = -1;
    for (int k = 0; k < KEYS; k++) e->key_toggle_owner[k] = -1;
    for (int b = 0; b < PE_MOUSE_BUTTONS; b++) e->mouse_toggle_owner[b] = -1;
    for (int s = 0; s < 2; s++) {
        stick_t *k = &e->stick[s];
        k->mode = S_PAD; k->to = s; k->dz = 0.12; k->outer = 0.95; k->sens = 1500; k->power = 1.5;
        k->flick360 = 4000; k->flicktime = 0.1; k->xs = 1; k->ys = 1; k->keys[0] = 13; k->keys[1] = 1; k->keys[2] = 0; k->keys[3] = 2;  // W S A D
        e->trig_soft[s] = 0.3; e->trig_full[s] = 0.95;
    }
    e->gyro_out = G_OFF; e->gyro_default = true; e->g_min = 8; e->g_max = 8; e->g_lo = 0; e->g_hi = 75;
    e->g_smooth = 0; e->g_tight = 0; e->g_xs = 1; e->g_ys = 1; e->g_yw = 1; e->g_rw = 0; e->g_stickfull = 300; e->g_stickmin = 0.1; e->g_stickpow = 1; e->g_autocal = true; e->g_scrollrate = 0.1; e->g_wheel = 45; e->g_wheeldead = 2;
    e->g_mincut = 5; e->g_beta = 0.05;
    for (int l = 0; l < MAX_LAYERS; l++) for (int s2 = 0; s2 < 2; s2++) e->stick_cfg[l][s2] = e->stick[s2];
    e->touch_sens = 1500; e->touch_scroll = 12; e->touch_zone = -1; e->touch_click_in = -1;
    e->tilt_angle = 30; e->menu_open = -1; e->menu_sel = -1;
    e->source_text = strdup(text);
    char *copy = strdup(text), *lsave;
    bool other_player = false;   // inside "player N begin" … "player N end" (or a controller's block): another profile
    for (char *line = strtok_r(copy, "\n", &lsave); line; line = strtok_r(NULL, "\n", &lsave)) {
        char *words[64]; int nw = 0; char *wsave;
        for (char *w = strtok_r(line, " \t\r", &wsave); w && nw < 64; w = strtok_r(NULL, " \t\r", &wsave)) words[nw++] = w;
        if (!nw) continue;
        // "controller <key> begin" … "end": a particular controller's own profile, read by Windows games' driver.
        if (!strcmp(words[0], "player") || !strcmp(words[0], "controller")) {
            if (nw >= 3 && !strcmp(words[2], "begin")) other_player = true;
            else if (nw >= 3 && !strcmp(words[2], "end")) other_player = false;
            continue;
        }
        if (other_player) continue;
        if (!strcmp(words[0], "route") && nw >= 3) {
            int in = pe_input_named(words[1]);
            const char *v = words[2];
            int route = !strcmp(v, "native") ? 1 : !strcmp(v, "both") ? 2 : !strcmp(v, "disabled") ? 3 : !strcmp(v, "mapped") ? 4 : 0;
            int L = 0;
            if (nw >= 4 && !strncmp(words[3], "layer=", 6)) { L = atoi(words[3] + 6); if (L < 1 || L >= MAX_LAYERS) continue; e->route_has[L] = true; }
            static const char *names[] = { "lstick", "rstick", "lt", "rt", "gyro", "touch", "tilt" };
            for (int c = 0; c < 7; c++) if (!strcmp(words[1], names[c])) {
                e->control_route_cfg[L][c] = route;
                if (L == 0) e->control_route[c] = route;
            }
            if (in >= 0 && in < PE_PAD_BUTTONS) {
                e->route_cfg[L][in] = route;
                if (L == 0) e->route[in] = route;
            }
            continue;
        }
        // A macro's steps are words of their own ("down:key:13"), not options.
        if (!strcmp(words[0], "macro") && nw > 1) {
            int n = atoi(words[1]); if (n < 0 || n >= MAX_MACROS) continue;
            macro_t *m = &e->macros[n];
            for (int i = 2; i < nw && m->n < MAX_STEPS; i++) {
                char *c = strchr(words[i], ':'); if (!c) continue;
                *c = 0; const char *k = words[i], *v = c + 1;
                mstep_t st = { 0 };
                if (!strcmp(k, "down") || !strcmp(k, "up")) { if (!parse_out(v, &st.o)) continue; st.kind = !strcmp(k, "down") ? MS_DOWN : MS_UP; }
                else if (!strcmp(k, "wait")) { st.kind = MS_WAIT; st.ms = atoi(v); if (st.ms < 0) st.ms = 0; if (st.ms > 60000) st.ms = 60000; }
                else if (!strcmp(k, "text")) {
                    size_t len = strlen(v) / 2; char *t = malloc(len + 1); if (!t) continue;
                    size_t j = 0; for (; j < len; j++) { int h = hexval(v[2 * j]), l2 = hexval(v[2 * j + 1]); if (h < 0 || l2 < 0) break; t[j] = (char)(h * 16 + l2); }
                    t[j] = 0; st.kind = MS_TEXT; st.text = t;
                } else continue;
                m->step[m->n++] = st;
            }
            continue;
        }
        // options
        const char *opt_k[64], *opt_v[64]; int no = 0;
        for (int i = 1; i < nw; i++) { char *eq = strchr(words[i], '='); if (eq) { *eq = 0; opt_k[no] = words[i]; opt_v[no] = eq + 1; no++; } }
        #define OPT(name) ({ const char *_r = NULL; for (int _i = 0; _i < no; _i++) if (!strcmp(opt_k[_i], name)) _r = opt_v[_i]; _r; })
        if (!strcmp(words[0], "gyro")) {
            int L = (int)opt_d(OPT("layer"), 0); if (L < 0 || L >= MAX_LAYERS) continue;
            gyro_cfg_t base; save_gyro(e, &base);
            const char *o = OPT("out");
            if (o) e->gyro_out = !strcmp(o, "mouse") ? G_MOUSE : !strcmp(o, "lstick") ? G_LSTICK : !strcmp(o, "rstick") ? G_RSTICK : !strcmp(o, "scroll") ? G_SCROLL : !strcmp(o, "wheel") ? G_WHEEL : G_OFF;
            e->g_world = opt_d(OPT("world"), 0) != 0; e->g_scrollrate = opt_d(OPT("scrollrate"), 0.1);
            e->g_wheel = opt_d(OPT("wheel"), 45); e->g_wheeldead = opt_d(OPT("wheeldead"), 2);
            const char *y = OPT("yaw");
            if (y) e->gyro_yaw = !strcmp(y, "roll") ? Y_ROLL : !strcmp(y, "both") ? Y_BOTH : Y_YAW;
            e->gyro_default = opt_d(OPT("on"), 1) != 0;
            e->g_min = opt_d(OPT("min"), e->g_min); e->g_max = opt_d(OPT("max"), e->g_min);
            e->g_lo = opt_d(OPT("lo"), e->g_lo); e->g_hi = opt_d(OPT("hi"), e->g_hi);
            e->g_smooth = opt_d(OPT("smooth"), 0); e->g_tight = opt_d(OPT("tight"), 0);
            parse_curve(e, OPT("curve"));
            e->g_invx = opt_d(OPT("invx"), 0) != 0; e->g_invy = opt_d(OPT("invy"), 0) != 0;
            e->g_stickfull = opt_d(OPT("stickfull"), 300); e->g_stickmin = opt_d(OPT("stickmin"), 0.1);
            e->g_stickpow = fmin(4, fmax(0.25, opt_d(OPT("stickpow"), 1)));
            const char *c = OPT("cal"); e->g_autocal = !c || strcmp(c, "off");
            e->g_xs = opt_d(OPT("xs"), 1); e->g_ys = opt_d(OPT("ys"), 1);
            double yw = e->gyro_yaw == Y_ROLL ? 0 : 1, rw = e->gyro_yaw == Y_YAW ? 0 : 1;
            e->g_yw = opt_d(OPT("yw"), yw); e->g_rw = opt_d(OPT("rw"), rw);
            e->g_euro = opt_d(OPT("euro"), 0) != 0; e->g_mincut = opt_d(OPT("mincut"), 5); e->g_beta = opt_d(OPT("beta"), 0.05);
            save_gyro(e, &e->gyro_cfg[L]); e->gyro_has[L] = true;
            if (L > 0) load_gyro(e, &base);
        } else if (!strcmp(words[0], "stick") && nw > 1) {
            int s = atoi(words[1]); if (s < 0 || s > 1) continue;
            int L = (int)opt_d(OPT("layer"), 0); if (L < 0 || L >= MAX_LAYERS) continue;
            stick_t *k = &e->stick_cfg[L][s];
            e->stick_has[L][s] = true;
            const char *m = OPT("mode");
            if (m) k->mode = !strcmp(m, "mouse") ? S_MOUSE : !strcmp(m, "flick") ? S_FLICK : !strcmp(m, "keys") ? S_KEYS : !strcmp(m, "none") ? S_NONE : !strcmp(m, "dirs") ? S_DIRS : !strcmp(m, "scroll") ? S_SCROLL : !strcmp(m, "drive") ? S_DRIVE : S_PAD;
            k->to = (int)opt_d(OPT("to"), s) ? 1 : 0;
            k->dz = opt_d(OPT("dz"), k->dz); k->outer = opt_d(OPT("outer"), k->outer);
            k->anti = fmax(0, fmin(0.5, opt_d(OPT("anti"), 0)));
            k->sens = opt_d(OPT("sens"), k->sens); k->power = opt_d(OPT("power"), k->power);
            k->flick360 = opt_d(OPT("flick360"), k->flick360); k->flicktime = opt_d(OPT("flicktime"), k->flicktime);
            k->invy = opt_d(OPT("invy"), 0) != 0;
            k->xs = opt_d(OPT("xs"), 1); k->ys = opt_d(OPT("ys"), 1);
            k->ramp = opt_d(OPT("ramp"), 0); k->ramptime = opt_d(OPT("ramptime"), 0.4); k->edge = opt_d(OPT("edge"), 0.9);
            k->vscroll = opt_d(OPT("vscroll"), 0) != 0;
            k->four = opt_d(OPT("ways"), 8) == 4;
            {
                // d0…d3 (up, down, left, right) = activation,width,scroll,speed,power; any left out or 0: the stick's own.
                static const char *dn[4] = { "d0", "d1", "d2", "d3" };
                for (int i = 0; i < 4; i++) {
                    double v[5] = { 0, 0, 0, 0, 0 };
                    const char *d = OPT(dn[i]);
                    if (d) sscanf(d, "%lf,%lf,%lf,%lf,%lf", &v[0], &v[1], &v[2], &v[3], &v[4]);
                    k->dact[i] = v[0] > 0 ? fmin(0.98, v[0]) : 0;
                    k->dwidth[i] = v[1] > 0 ? fmax(10, fmin(180, v[1])) : 0;
                    k->dscroll[i] = v[2] != 0 || (k->vscroll && i < 2);
                    k->dspeed[i] = v[3] > 0 ? fmin(100000, v[3]) : 0;
                    k->dpower[i] = v[4] > 0 ? fmax(0.2, fmin(6, v[4])) : 0;
                }
            }
            k->ring = fmax(0.3, fmin(1, opt_d(OPT("ring"), 0.9)));
            k->touchonly = opt_d(OPT("touch"), 0) != 0;
            const char *ks = OPT("keys");
            if (ks) sscanf(ks, "%d,%d,%d,%d", &k->keys[0], &k->keys[1], &k->keys[2], &k->keys[3]);
        } else if (!strcmp(words[0], "trigger") && nw > 1) {
            int t = atoi(words[1]); if (t < 0 || t > 1) continue;
            const char *m = OPT("mode"); if (m) e->trig_mode[t] = !strcmp(m, "none") ? 1 : 0;
            e->trig_soft[t] = opt_d(OPT("soft"), e->trig_soft[t]); e->trig_full[t] = opt_d(OPT("full"), e->trig_full[t]);
            { double mid = opt_d(OPT("mid"), 0); e->trig_mid[t] = mid > 0 ? fmax(0.05, fmin(0.98, mid)) : 0; }
            e->trig_behavior[t] = (int)fmax(0, fmin(3, opt_d(OPT("behavior"), 0)));
            e->trig_delay[t] = fmax(0.01, fmin(0.5, opt_d(OPT("delay"), 0.15)));
            e->trig_distance[t] = fmax(0.01, fmin(0.5, opt_d(OPT("distance"), 0.08)));
            e->trig_adz[t] = fmax(0, fmin(0.9, opt_d(OPT("adz"), 0)));
            e->trig_aout[t] = fmax(e->trig_adz[t] + 0.05, fmin(1, opt_d(OPT("aout"), 1)));
            e->trig_acurve[t] = fmax(0.25, fmin(4, opt_d(OPT("acurve"), 1)));
        } else if (!strcmp(words[0], "touch")) {
            const char *m = OPT("mode");
            e->touch_mode = !m ? TM_OFF : !strcmp(m, "mouse") ? TM_MOUSE : !strcmp(m, "scroll") ? TM_SCROLL : !strcmp(m, "zones") ? TM_ZONES : TM_OFF;
            e->touch_sens = opt_d(OPT("sens"), 1500); e->touch_scroll = opt_d(OPT("scroll"), 12);
        } else if (!strcmp(words[0], "tilt")) {
            e->tilt_angle = opt_d(OPT("angle"), 30); e->tilt_invx = opt_d(OPT("invx"), 0) != 0; e->tilt_invy = opt_d(OPT("invy"), 0) != 0;
        } else if (!strcmp(words[0], "seq") && nw > 1) {
            int n = atoi(words[1]); if (n < 0 || n >= MAX_SEQS) continue;
            seq_t *q = &e->seqs[n]; q->n = 0;
            const char *in = OPT("in");
            if (in) {
                char buf[256]; strncpy(buf, in, sizeof buf - 1); buf[sizeof buf - 1] = 0;
                char *sv, *t = strtok_r(buf, ",", &sv);
                while (t && q->n < 8) { int i = pe_input_named(t); if (i >= 0) q->in[q->n++] = i; t = strtok_r(NULL, ",", &sv); }
            }
            q->step = opt_d(OPT("step"), 0.4);
            const char *o = OPT("out"); if (o) parse_outs(o, &q->out);
            if (q->n < 2) q->n = 0;
        } else if (!strcmp(words[0], "menu") && nw > 1) {
            int n = atoi(words[1]); if (n < 0 || n >= MAX_MENUS) continue;
            menu_t *mn = &e->menus[n]; mn->set = true; mn->layout = (int)fmax(0, fmin(3, opt_d(OPT("layout"), 0)));
            double pick = opt_d(OPT("stick"), 1); mn->stick = pick == 0 ? 0 : pick == 2 ? 2 : 1; mn->n = 0;
            for (int i = 0; i < 8; i++) {
                char key[4]; snprintf(key, sizeof key, "s%d", i);
                const char *o = OPT(key); if (!o) break;
                parse_outs(o, &mn->slice[i]); mn->n = i + 1;
            }
        } else if (!strcmp(words[0], "device") && nw > 1) {
            int d = atoi(words[1]); if (d < 1 || d > PE_MAX_DEVICES) continue;
            device_t *v = &e->dev[d];
            v->set = true;
            v->vendor = (int)opt_d(OPT("vendor"), 0); v->product = (int)opt_d(OPT("product"), 0); v->nth = (int)opt_d(OPT("nth"), 0);
            const char *k = OPT("kind"); v->gamepad = k && !strcmp(k, "gamepad");
            v->join = v->gamepad && opt_d(OPT("join"), 0) != 0;
            if (d > e->ndev) e->ndev = d;
        } else if (!strcmp(words[0], "axis") && nw > 2) {
            int d = atoi(words[1]), n = atoi(words[2]);
            if (d < 1 || d > PE_MAX_DEVICES || n < 0 || n >= PE_DEV_AXES) continue;
            dev_axis_t *a = &e->dev[d].ax[n];
            a->set = true;
            const char *m = OPT("mode"); a->mode = m && !strcmp(m, "pad") ? A_PAD : m && !strcmp(m, "mouse") ? A_MOUSE : A_OFF;
            const char *t = OPT("to");
            static const char *tos[] = { "lx", "ly", "rx", "ry", "lt", "rt" };
            a->to = 0;
            if (t) { for (int i = 0; i < 6; i++) if (!strcmp(t, tos[i])) a->to = i; if (!strcmp(t, "x")) a->to = 0; if (!strcmp(t, "y")) a->to = 1; }
            a->inv = opt_d(OPT("inv"), 0) != 0; a->half = opt_d(OPT("half"), 0) != 0;
            a->dz = opt_d(OPT("dz"), 0.05); a->sens = opt_d(OPT("sens"), 1500); a->power = opt_d(OPT("power"), 1.5); a->press = opt_d(OPT("press"), 0.5);
        } else if (!strcmp(words[0], "bind") && nw > 2) {
            int l = atoi(words[1]), in = pe_input_named(words[2]);
            if (l < 0 || l >= MAX_LAYERS || in < 0) continue;
            binding_t *b = &e->bind[l][in];
            memset(b, 0, sizeof *b);
            b->set = true; b->sim_with = -1; b->hold_time = 0.2; b->double_time = 0.22;
            const char *v;
            if ((v = OPT("press"))) parse_outs(v, &b->press);
            if ((v = OPT("tap"))) parse_outs(v, &b->tap);
            if ((v = OPT("hold"))) parse_outs(v, &b->hold);
            if ((v = OPT("double"))) parse_outs(v, &b->dbl);
            if ((v = OPT("simout"))) parse_outs(v, &b->sim);
            if ((v = OPT("sim"))) b->sim_with = pe_input_named(v);
            b->turbo = opt_d(OPT("turbo"), 0) / 1000.0;
            b->hold_time = opt_d(OPT("holdtime"), b->hold_time); b->double_time = opt_d(OPT("doubletime"), b->double_time);
            if ((v = OPT("release"))) parse_outs(v, &b->release);
            if ((v = OPT("longhold"))) parse_outs(v, &b->lhold);
            b->long_time = fmax(b->hold_time + 0.1, opt_d(OPT("longtime"), 0.8));
            b->instant = opt_d(OPT("instant"), 0) != 0;
            if ((v = OPT("cycle"))) {
                char cb[256]; strncpy(cb, v, sizeof cb - 1); cb[sizeof cb - 1] = 0;
                char *cs, *ct = strtok_r(cb, "|", &cs);
                while (ct && b->ncyc < MAX_CYCLE) { parse_outs(ct, &b->cyc[b->ncyc]); if (b->cyc[b->ncyc].n) b->ncyc++; ct = strtok_r(NULL, "|", &cs); }
            }
            // tap with nothing else behaves as press
            if (b->tap.n && !b->hold.n && !b->dbl.n && !b->press.n) { b->press = b->tap; b->tap.n = 0; }
        }
        #undef OPT
    }
    free(copy);
    for (int s2 = 0; s2 < 2; s2++) { e->stick[s2] = e->stick_cfg[0][s2]; e->stick_has[0][s2] = true; }
    if (!e->gyro_has[0]) { save_gyro(e, &e->gyro_cfg[0]); e->gyro_has[0] = true; }
    load_gyro(e, &e->gyro_cfg[0]);
    // A device that joins the controller: its sticks and triggers are the controller's unless set otherwise.
    for (int d = 1; d <= PE_MAX_DEVICES; d++) {
        device_t *v = &e->dev[d];
        for (int n = 0; n < PE_DEV_AXES; n++) {
            dev_axis_t *a = &v->ax[n];
            if (!a->set) { a->dz = 0.05; a->sens = 1500; a->power = 1.5; a->press = 0.5; if (v->join && n < 6) { a->mode = A_PAD; a->to = n; a->dz = 0; } }
        }
    }
    e->uses_gyro = false;
    e->world_on = false;
    for (int l = 0; l < MAX_LAYERS; l++) if (e->gyro_has[l] && e->gyro_cfg[l].out != G_OFF) { e->uses_gyro = true; if (e->gyro_cfg[l].world) e->world_on = true; }
    for (int i = PE_TILT_LEFT; i <= PE_TILT_BACK; i++) for (int l = 0; l < MAX_LAYERS; l++) if (e->bind[l][i].set) e->tilt_on = true;
    e->shown_layer = 0; e->shown_gyro = e->gyro_out == G_OFF ? -1 : e->gyro_default ? 1 : 0;
    for (int i = 0; i < 2; i++) e->stick[i].last_angle = NAN;
    return e;
}

void pe_destroy(pe_engine *e) {
    if (!e) return;
    for (int m = 0; m < MAX_MACROS; m++) for (int i = 0; i < e->macros[m].n; i++) free(e->macros[m].step[i].text);
    free(e->source_text);
    free(e);
}
bool pe_uses_touch(const pe_engine *e) { return e && e->touch_mode != TM_OFF && e->control_route[5] != 1 && e->control_route[5] != 3; }
// Also true when the gyro turns about gravity: that needs the accelerometer too.
bool pe_uses_tilt(const pe_engine *e) { return e && ((e->tilt_on && e->control_route[6] != 1 && e->control_route[6] != 3) || e->world_on); }
bool pe_uses_gyro(const pe_engine *e) { return e && e->uses_gyro && e->control_route[4] != 1 && e->control_route[4] != 3; }

// MARK: Outputs

static void timer_add(pe_engine *e, double at, int kind, int a, int b) {
    if (e->ntimers >= MAX_TIMERS) return;
    e->timers[e->ntimers++] = (timer_t_){ at, kind, a, b };
}
static void timers_cancel(pe_engine *e, int kind, int a) {
    for (int i = 0; i < e->ntimers; i++)
        if (e->timers[i].kind == kind && e->timers[i].a == a) { e->timers[i] = e->timers[--e->ntimers]; i--; }
}

static void emit_axis(pe_engine *e, int axis, int v) {
    if (v < -32768) v = -32768; if (v > 32767) v = 32767;
    if (e->axis_out[axis] == v) return;
    e->axis_out[axis] = v;
    if (e->sink.pad_axis) e->sink.pad_axis(e->sink.ctx, axis, v);
}
static void update_triggers(pe_engine *e);
static int drive_trigger(const pe_engine *e, int t);

static bool gyro_enabled(const pe_engine *e);
static bool layer_active(const pe_engine *e, int l);
// The layers that are on, front first (the one that came on last), then the base layer. Returns how many.
static int layer_stack(const pe_engine *e, int out[MAX_LAYERS]) {
    int n = 0;
    for (int l = MAX_LAYERS - 1; l > 0; l--) {
        if (!layer_active(e, l)) continue;
        int i = n++;
        while (i > 0 && e->layer_seq[out[i - 1]] < e->layer_seq[l]) { out[i] = out[i - 1]; i--; }
        out[i] = l;
    }
    out[n++] = 0;
    return n;
}
static int top_layer(const pe_engine *e) {
    int st[MAX_LAYERS]; layer_stack(e, st);
    return st[0];
}
// Tells the sink when the layer or the gyro switch changes (for an on-screen note).
static void report_state(pe_engine *e) {
    int l = top_layer(e), g = e->gyro_out == 0 ? -1 : gyro_enabled(e) ? 1 : 0;
    if (l == e->shown_layer && g == e->shown_gyro) return;
    e->shown_layer = l; e->shown_gyro = g;
    if (e->sink.state) e->sink.state(e->sink.ctx, l, g);
}

static void out_set(pe_engine *e, out_t o, bool down) {
    if (e->releasing && down) return;
    int d = down ? 1 : -1;
    switch (o.kind) {
    case O_PAD: {
        int r = e->pad_ref[o.code] += d; if (r < 0) e->pad_ref[o.code] = r = 0;
        if ((down && r == 1) || (!down && r == 0)) if (e->sink.pad_button) e->sink.pad_button(e->sink.ctx, o.code, down);
        break; }
    case O_TRIG: {
        int r = e->trig_ref[o.code] += d; if (r < 0) e->trig_ref[o.code] = r = 0;
        int ci = e->current_input, src = ci == PE_LT || ci == PE_LT_FULL ? 0 : ci == PE_RT || ci == PE_RT_FULL ? 1 : -1;
        if (src >= 0) { int *f = &e->trig_from[o.code][src]; *f += d; if (*f < 0) *f = 0; }
        if (r == 0) e->trig_from[o.code][0] = e->trig_from[o.code][1] = 0;
        update_triggers(e); break; }
    case O_KEY: {
        int r = e->key_ref[o.code] += d; if (r < 0) e->key_ref[o.code] = r = 0;
        if ((down && r == 1) || (!down && r == 0)) if (e->sink.key) e->sink.key(e->sink.ctx, o.code, down);
        break; }
    case O_MOUSE: {
        int r = e->mouse_ref[o.code] += d; if (r < 0) e->mouse_ref[o.code] = r = 0;
        if ((down && r == 1) || (!down && r == 0)) if (e->sink.mouse_button) e->sink.mouse_button(e->sink.ctx, o.code, down);
        break; }
    case O_PAD_TOGGLE:
        if (down) { e->pad_toggle[o.code] = !e->pad_toggle[o.code]; e->pad_toggle_owner[o.code] = e->pad_toggle[o.code] ? e->current_input : -1; out_set(e, (out_t){ O_PAD, o.code }, e->pad_toggle[o.code]); }
        break;
    case O_TRIG_TOGGLE:
        if (down) { e->trig_toggle[o.code] = !e->trig_toggle[o.code]; e->trig_toggle_owner[o.code] = e->trig_toggle[o.code] ? e->current_input : -1;
                    int ci = e->current_input; e->current_input = -1; out_set(e, (out_t){ O_TRIG, o.code }, e->trig_toggle[o.code]); e->current_input = ci; }
        break;
    case O_KEY_TOGGLE:
        if (down) { e->key_toggle[o.code] = !e->key_toggle[o.code]; e->key_toggle_owner[o.code] = e->key_toggle[o.code] ? e->current_input : -1; out_set(e, (out_t){ O_KEY, o.code }, e->key_toggle[o.code]); }
        break;
    case O_MOUSE_TOGGLE:
        if (down) { e->mouse_toggle[o.code] = !e->mouse_toggle[o.code]; e->mouse_toggle_owner[o.code] = e->mouse_toggle[o.code] ? e->current_input : -1; out_set(e, (out_t){ O_MOUSE, o.code }, e->mouse_toggle[o.code]); }
        break;
    case O_WHEEL: if (down && e->sink.wheel) e->sink.wheel(e->sink.ctx, o.code); break;
    case O_HWHEEL: if (down && e->sink.hwheel) e->sink.hwheel(e->sink.ctx, o.code); break;
    case O_GYRO_ON: e->gyro_on_holds += d; if (e->gyro_on_holds < 0) e->gyro_on_holds = 0; break;
    case O_GYRO_OFF: e->gyro_off_holds += d; if (e->gyro_off_holds < 0) e->gyro_off_holds = 0; break;
    case O_GYRO_TOGGLE: if (down) { e->gyro_toggled = !e->gyro_toggled; e->gyro_toggle_owner = e->gyro_toggled ? e->current_input : -1; } break;
    case O_LAYER_HOLD:
        if (down && e->layer_holds[o.code] == 0 && !e->layer_toggled[o.code]) e->layer_seq[o.code] = ++e->layer_clock;
        e->layer_holds[o.code] += d; if (e->layer_holds[o.code] < 0) e->layer_holds[o.code] = 0; break;
    case O_LAYER_TOGGLE:
        if (down) {
            e->layer_toggled[o.code] = !e->layer_toggled[o.code]; e->layer_toggle_owner[o.code] = e->layer_toggled[o.code] ? e->current_input : -1;
            if (e->layer_toggled[o.code]) e->layer_seq[o.code] = ++e->layer_clock;
        }
        break;
    case O_LAYER_BASE:
        if (down) for (int l = 1; l < MAX_LAYERS; l++) { e->layer_toggled[l] = false; e->layer_toggle_owner[l] = -1; }
        break;
    case O_MACRO:
        if (down && !e->macro_run[o.code] && e->macros[o.code].n) { e->macro_owner[o.code] = e->current_input; e->macro_run[o.code] = true; e->macro_pos[o.code] = 0; e->macro_held[o.code].n = 0; run_macro(e, o.code, e->last_tick); }
        break;
    case O_MENU: if (down) { e->menu_owner = e->current_input; menu_begin(e, o.code); } else if (e->menu_open == o.code && e->menus[o.code].layout != 3) menu_end(e); break;
    case O_KEYBOARD: if (down && e->sink.menu) e->sink.menu(e->sink.ctx, PE_KEYBOARD_MENU, 1); break;
    case O_CALIBRATE: if (down) pe_calibrate(e, e->last_tick); break;
    case O_RUMBLE: if (down && e->sink.menu) e->sink.menu(e->sink.ctx, PE_RUMBLE_MENU, 1); break;
    case O_OVERLAY: if (e->sink.menu) e->sink.menu(e->sink.ctx, PE_OVERLAY_MENU, down ? 1 : 0); break;
    case O_OVERLAY_SHOW: if (down && e->sink.menu) e->sink.menu(e->sink.ctx, PE_OVERLAY_SHOW_MENU, 1); break;
    case O_OVERLAY_MAPS_HOLD: if (e->sink.menu) e->sink.menu(e->sink.ctx, PE_OVERLAY_MAPS_HOLD_MENU, down ? 1 : 0); break;
    case O_OVERLAY_MAPS_TOGGLE: if (down && e->sink.menu) e->sink.menu(e->sink.ctx, PE_OVERLAY_MAPS_TOGGLE_MENU, 1); break;
    case O_OVERLAY_STYLE: if (down && e->sink.menu) e->sink.menu(e->sink.ctx, PE_OVERLAY_STYLE_MENU, 1); break;
    case O_OVERLAY_RECENTER: if (down && e->sink.menu) e->sink.menu(e->sink.ctx, PE_OVERLAY_RECENTER_MENU, 1); break;
    case O_ROUTINE: if (down && e->sink.menu) e->sink.menu(e->sink.ctx, PE_ROUTINE_MENU + o.code, 1); break;
    case O_HEAD_CENTER: if (down && e->sink.menu) e->sink.menu(e->sink.ctx, PE_HEAD_CENTER_MENU, 1); break;
    case O_HEAD_PRECISE: if (e->sink.menu) e->sink.menu(e->sink.ctx, PE_HEAD_PRECISE_MENU, down ? 1 : 0); break;
    default: break;
    }
    if (o.kind == O_LAYER_HOLD || o.kind == O_LAYER_TOGGLE || o.kind == O_LAYER_BASE) apply_layers(e);
    if ((o.kind >= O_GYRO_ON && o.kind <= O_LAYER_TOGGLE) || o.kind == O_LAYER_BASE) report_state(e);
}
static void outs_set(pe_engine *e, const outs_t *o, bool down) {
    if (down) for (int i = 0; i < o->n; i++) out_set(e, o->o[i], true);
    else for (int i = o->n - 1; i >= 0; i--) out_set(e, o->o[i], false);
}
// Persistent controller outputs have the same independent ownership as key/mouse latches.
static void clear_controller_toggles(pe_engine *e, const bool *affected) {
    for (int b = 0; b < PE_PAD_BUTTONS; b++) {
        int owner = e->pad_toggle_owner[b];
        if (e->pad_toggle[b] && owner >= 0 && owner < PE_ALL_INPUTS && affected[owner]) {
            e->pad_toggle[b] = false; e->pad_toggle_owner[b] = -1;
            out_set(e, (out_t){ O_PAD, (short)b }, false);
        }
    }
    for (int t = 0; t < 2; t++) {
        int owner = e->trig_toggle_owner[t];
        if (e->trig_toggle[t] && owner >= 0 && owner < PE_ALL_INPUTS && affected[owner]) {
            e->trig_toggle[t] = false; e->trig_toggle_owner[t] = -1;
            out_set(e, (out_t){ O_TRIG, (short)t }, false);
        }
    }
}
// Down now, up after a short pulse (taps). Stored in a timer by value.
static void pulse(pe_engine *e, const outs_t *o, double now) {
    if (e->releasing || e->ntimers >= MAX_TIMERS) return;
    outs_set(e, o, true);
    int slot = -1;
    for (int i = 0; i < MAX_TIMERS; i++) { bool used = false; for (int t = 0; t < e->ntimers; t++) if (e->timers[t].kind == T_RELEASE_OUTS && e->timers[t].a == i) used = true; if (!used) { slot = i; break; } }
    if (slot < 0) { outs_set(e, o, false); return; }
    e->pulse_store[slot] = *o; e->pulse_owner[slot] = e->current_input;
    timer_add(e, now + PULSE, T_RELEASE_OUTS, slot, 0);
}

// MARK: Layers and lookup

static bool layer_active(const pe_engine *e, int l) { return l == 0 || e->layer_holds[l] > 0 || e->layer_toggled[l]; }
static const binding_t *lookup(const pe_engine *e, int in) {
    int st[MAX_LAYERS], n = layer_stack(e, st);
    for (int i = 0; i < n; i++) if (e->bind[st[i]][in].set) return &e->bind[st[i]][in];
    return NULL;
}

// MARK: Buttons

static void input_down(pe_engine *e, int in, double now);
static void input_up(pe_engine *e, int in, double now);
// The controller button an input stays when nothing is set for it: the controller's own, and the buttons of a
// device that joins it. -1: nothing.
static int pass_target(const pe_engine *e, int in) {
    if (in < PE_PAD_BUTTONS) return e->route[in] == 4 ? -1 : in;
    int slot = dev_slot(in);
    if (slot && e->dev[slot].join && dev_key(in) < PE_PAD_BUTTONS) return dev_key(in);
    return -1;
}

static void begin_press(pe_engine *e, int in, const binding_t *b, double now) {
    press_t *p = &e->press[in];
    // A binding that only has a simultaneous-press part leaves the button as itself otherwise.
    p->rel = b && b->release.n ? b : NULL;
    // Only a release action (or a together part): the button stays itself while held.
    if (b && !b->press.n && !b->tap.n && !b->hold.n && !b->dbl.n && !b->ncyc && !b->lhold.n) b = NULL;
    p->b = b; p->since = now; p->passthrough = false; p->turbo_off = false;
    if (!b) {
        p->phase = P_PRESS; p->passthrough = true;
        int t = pass_target(e, in);
        if (t >= 0) { out_t o = { O_PAD, (short)t }; out_set(e, o, true); }
        return;
    }
    // A tap set to fire at once does, and a hold or double tap can still follow.
    if (b->instant && b->tap.n) pulse(e, &b->tap, now);
    // A cycle: this press does the next set, in place of press.
    const outs_t *pr = &b->press;
    if (b->ncyc) { pr = &b->cyc[e->cycle_pos[in] % b->ncyc]; e->cycle_pos[in] = (unsigned char)((e->cycle_pos[in] + 1) % b->ncyc); }
    if (b->hold.n || b->lhold.n || (b->tap.n && pr->n == 0 && b->dbl.n == 0)) {
        p->phase = P_WAIT_HOLD;
        if (pr->n) { outs_set(e, pr, true); p->active = *pr; } else p->active.n = 0;
        timer_add(e, now + b->hold_time, T_HOLD, in, 0);
        return;
    }
    if (b->dbl.n) {     // tap waits to see if a second press follows
        p->phase = P_WAIT_DOUBLE;
        if (pr->n) { outs_set(e, pr, true); p->active = *pr; } else p->active.n = 0;
        return;
    }
    p->phase = P_PRESS;
    p->active = *pr;
    outs_set(e, pr, true);
    if (b->turbo > 0) timer_add(e, now + b->turbo, T_TURBO, in, 1);
}

static void check_sequences(pe_engine *e, int in, double now) {
    if (e->nhist && now - e->hist_t[e->nhist - 1] > 2) e->nhist = 0;
    if (e->nhist == 8) { memmove(e->hist_in, e->hist_in + 1, 7 * sizeof(int)); memmove(e->hist_t, e->hist_t + 1, 7 * sizeof(double)); e->nhist = 7; }
    e->hist_in[e->nhist] = in; e->hist_t[e->nhist] = now; e->nhist++;
    for (int q = 0; q < MAX_SEQS; q++) {
        const seq_t *sq = &e->seqs[q];
        if (sq->n < 2 || sq->n > e->nhist) continue;
        int base = e->nhist - sq->n; bool ok = true;
        for (int i = 0; i < sq->n && ok; i++) {
            if (e->hist_in[base + i] != sq->in[i]) ok = false;
            if (i > 0 && e->hist_t[base + i] - e->hist_t[base + i - 1] > sq->step) ok = false;
        }
        if (ok) { e->nhist = 0; pulse(e, &sq->out, now); return; }
    }
}
static void input_down_impl(pe_engine *e, int in, double now);
static void input_down(pe_engine *e, int in, double now) {
    int old = e->current_input; e->current_input = in;
    input_down_impl(e, in, now); e->current_input = old;
}
static void input_down_impl(pe_engine *e, int in, double now) {
    press_t *p = &e->press[in];
    check_sequences(e, in, now);
    if (p->phase == P_WAIT_DOUBLE && p->b && p->b->dbl.n && now - p->since <= p->b->double_time) {
        // second press: the double binding
        timers_cancel(e, T_DOUBLE_WAIT, in);
        p->phase = P_DOUBLE; p->active = p->b->dbl;
        outs_set(e, &p->b->dbl, true);
        return;
    }
    if (p->phase == P_WAIT_DOUBLE) {     // too late for a double: the pending tap fires first
        timers_cancel(e, T_DOUBLE_WAIT, in);
        if (p->b && p->b->tap.n && !p->b->instant) pulse(e, &p->b->tap, now);
        p->phase = P_IDLE;
    }
    if (p->phase != P_IDLE) return;
    p->turbo_off = false;
    const binding_t *b = lookup(e, in);
    // Simultaneous press: wait briefly for the partner.
    if (b && b->sim_with >= 0) {
        int partner = b->sim_with;
        press_t *q = &e->press[partner];
        if (q->phase == P_SIM_PENDING && now - q->since <= SIM_WINDOW) {
            timers_cancel(e, T_SIM_WAIT, partner);
            const binding_t *qb = q->b;
            const outs_t *so = b->sim.n ? &b->sim : (qb ? &qb->sim : &b->sim);
            p->phase = P_SIM; q->phase = P_SIM; p->b = b;
            p->active = *so; q->active.n = 0;
            outs_set(e, so, true);
            return;
        }
        p->phase = P_SIM_PENDING; p->b = b; p->since = now;
        timer_add(e, now + SIM_WINDOW, T_SIM_WAIT, in, 0);
        return;
    }
    // A partner may be pending on us even though our own binding doesn't name it.
    for (int other = 0; other < PE_ALL_INPUTS; other++) {
        press_t *q = &e->press[other];
        if (q->phase == P_SIM_PENDING && q->b && q->b->sim_with == in && now - q->since <= SIM_WINDOW) {
            timers_cancel(e, T_SIM_WAIT, other);
            p->phase = P_SIM; q->phase = P_SIM; p->b = b;
            p->active = q->b->sim; q->active.n = 0;
            outs_set(e, &q->b->sim, true);
            return;
        }
    }
    begin_press(e, in, b, now);
}

static void input_up_impl(pe_engine *e, int in, double now);
static void input_up(pe_engine *e, int in, double now) {
    int old = e->current_input; e->current_input = in;
    // Its release action (if it has one) fires as it's let go, whatever it did while held.
    const binding_t *rb = e->press[in].phase != P_IDLE ? e->press[in].rel : NULL;
    input_up_impl(e, in, now);
    if (rb && rb->release.n) pulse(e, &rb->release, now);
    e->current_input = old;
}
static void input_up_impl(pe_engine *e, int in, double now) {
    press_t *p = &e->press[in];
    switch (p->phase) {
    case P_IDLE: return;
    case P_SIM_PENDING:                  // released before the partner came: a normal quick press
        timers_cancel(e, T_SIM_WAIT, in);
        p->phase = P_IDLE;
        begin_press(e, in, p->b, now);
        input_up(e, in, now);
        return;
    case P_WAIT_HOLD:
        timers_cancel(e, T_HOLD, in);
        outs_set(e, &p->active, false);
        if (p->b->dbl.n) { p->phase = P_WAIT_DOUBLE; p->since = now; p->active.n = 0; timer_add(e, now + p->b->double_time, T_DOUBLE_WAIT, in, 0); return; }
        if (p->b->tap.n && !p->b->instant) pulse(e, &p->b->tap, now);
        p->phase = P_IDLE;
        return;
    case P_WAIT_DOUBLE:
        outs_set(e, &p->active, false); p->active.n = 0;
        p->since = now;
        timer_add(e, now + p->b->double_time, T_DOUBLE_WAIT, in, 0);
        return;                          // stays waiting
    default:
        timers_cancel(e, T_TURBO, in); timers_cancel(e, T_LONG, in);
        if (p->passthrough) { int t = pass_target(e, in); if (t >= 0) { out_t o = { O_PAD, (short)t }; out_set(e, o, false); } }
        else if (!p->turbo_off) outs_set(e, &p->active, false);
        p->active.n = 0; p->phase = P_IDLE; p->passthrough = false;
        return;
    }
}

// A virtual input (a stick direction, a touchpad zone, a tilt, a device's part) pressed or let go.
static void set_input(pe_engine *e, int in, bool down, double now) {
    if (e->physical[in] == down) return;
    e->physical[in] = down;
    if (down) input_down(e, in, now); else input_up(e, in, now);
}
// Stick flicks: pushed from near the centre out to the edge and back within FLICK_TIME, a tap of the direction it
// went (held FLICK_HOLD so a binding sees a press). A push held out longer is not a flick. Only worked out while
// one of the stick's flicks is set, so a stick without them pays nothing.
#define FLICK_TIME 0.25
#define FLICK_HOLD 0.05
#define FLICK_OUT 0.85
#define FLICK_IN 0.3
static bool bound_anywhere(const pe_engine *e, int in);
static void stick_flicks(pe_engine *e, int s, double x, double y, double now) {
    int base = s ? PE_RS_FLICK_UP : PE_LS_FLICK_UP;
    bool any = false;
    for (int d = 0; d < 4 && !any; d++) any = bound_anywhere(e, base + d);
    if (!any) { e->flk_armed[s] = false; e->flk_ready[s] = true; return; }
    double m = sqrt(x * x + y * y);
    if (e->flk_armed[s] && now - e->flk_out[s] > FLICK_TIME) e->flk_armed[s] = false;     // held out: not a flick
    if (e->flk_armed[s]) {
        if (m < FLICK_IN) {
            e->flk_armed[s] = false; e->flk_ready[s] = true;
            int in = base + e->flk_dir[s];
            if (!e->physical[in]) { set_input(e, in, true, now); timer_add(e, now + FLICK_HOLD, T_INPUT_UP, in, 0); }
        }
        return;
    }
    if (m < FLICK_IN) { e->flk_ready[s] = true; return; }
    if (e->flk_ready[s] && m >= FLICK_OUT) {
        e->flk_ready[s] = false; e->flk_armed[s] = true; e->flk_out[s] = now;
        // 0 up, 1 down, 2 left, 3 right (y up).
        e->flk_dir[s] = fabs(y) >= fabs(x) ? (y > 0 ? 0 : 1) : (x < 0 ? 2 : 3);
    }
}
static int touch_zone_of(double x, double y) { return (x >= 0.5) + 2 * (y >= 0.5); }

void pe_pad_zone(pe_engine *e, int input, bool down, double now) {
    if (!e || input < PE_LPAD_UP || input >= PE_INPUTS) return;
    set_input(e, input, down, now);
}
bool pe_input_bound(const pe_engine *e, int input) {
    return e && input >= 0 && input < PE_ALL_INPUTS && lookup(e, input) != NULL;
}

void pe_button(pe_engine *e, int button, bool down, double now) {
    // The Steam Controller (2026)'s extra click and touch sensors: inputs like any other, never sent on as a
    // controller button (the controller presented to games has none).
    if (e && button >= PE_RPAD_CLICK && button < PE_INPUTS) {
        pe_tick(e, now); set_input(e, button, down, now);
        // A stick that moves only while touched: its thumb arriving or leaving moves it or centres it now.
        if (button == PE_LS_TOUCH || button == PE_RS_TOUCH) {
            int s = button == PE_RS_TOUCH;
            if (down) e->stick_touch_seen[s] = true;
            if (e->stick[s].touchonly) pe_axis(e, s ? PE_AXIS_RX : PE_AXIS_LX, e->raw_axis[s ? PE_AXIS_RX : PE_AXIS_LX], now);
        }
        return;
    }
    if (!e || button < 0 || button >= PE_PAD_BUTTONS) return;
    if (e->menu_consumed[button]) { if (!down) e->menu_consumed[button] = false; return; }
    if (down && e->menu_open >= 0 && e->menus[e->menu_open].layout == 3) {
        pe_tick(e, now);
        static const int keys[8] = { PE_A, PE_B, PE_X, PE_Y, PE_LB, PE_RB, PE_BACK, PE_START };
        if (button == PE_GUIDE) { e->menu_consumed[button] = true; close_menu_without_action(e); return; }
        for (int i = 0; i < e->menus[e->menu_open].n; i++) if (keys[i] == button) {
            e->menu_consumed[button] = true; e->menu_sel = i;
            int old_origin = e->current_input; e->current_input = e->menu_owner;
            menu_end(e); e->current_input = old_origin; return;
        }
    }
    // A release follows the route its press started under, so changing layers while it's held can't strand it
    // (a layer-hold button pressed in a mapped layer still ends the hold in a layer that passes the controller on).
    int route = down ? e->route[button] : e->route_press[button];
    if (down) e->route_press[button] = route;
    if (route) {
        if (e->route_down[button] == down) return;
        e->route_down[button] = down;
        if (route == 1 || route == 2)
            out_set(e, (out_t){ O_PAD, (short)button }, down);
        if (route != 2 && route != 4) return;
    }
    // With touchpad zones, a click counts as a click in the zone under the finger (when that's set to something).
    if (button == PE_TOUCHPAD && e->touch_mode == TM_ZONES) {
        if (down && e->f_down[0] && e->touch_click_in < 0) {
            int zi = PE_TC1 + touch_zone_of(e->f_x[0], e->f_y[0]);
            if (lookup(e, zi)) { pe_tick(e, now); e->touch_click_in = zi; set_input(e, zi, true, now); return; }
        } else if (!down && e->touch_click_in >= 0) { pe_tick(e, now); set_input(e, e->touch_click_in, false, now); e->touch_click_in = -1; return; }
    }
    if (e->physical[button] == down) return;
    e->physical[button] = down;
    pe_tick(e, now);
    if (down) input_down(e, button, now); else input_up(e, button, now);
}

// MARK: Triggers

// What the devices' axes add to one of the controller's (sticks −1…1 y down, like SDL; triggers 0…1).
static double dev_pad(const pe_engine *e, int target) {
    double sum = 0;
    for (int d = 1; d <= e->ndev; d++) for (int n = 0; n < PE_DEV_AXES; n++) {
        const dev_axis_t *a = &e->dev[d].ax[n];
        if (a->mode == A_PAD && a->to == target) sum += target >= 4 ? fmax(0, a->v) : a->v;
    }
    return sum;
}
// The trigger (0 left, 1 right) a trigger's soft pull is plainly set to (held while pulled, nothing else), or -1.
// Such a trigger is a remapped trigger, not a button: it follows the whole pull from rest, like one left as itself.
// Trigger s's pull (0…32767) as it's sent on as a trigger: its dead zone, full point and curve applied. With the
// defaults (0, 1, 1) it's the raw value, untouched.
static int shaped_trigger(const pe_engine *e, int s) {
    int raw = e->raw_axis[PE_AXIS_LT + s];
    double dz = e->trig_adz[s], out = e->trig_aout[s] > 0 ? e->trig_aout[s] : 1, curve = e->trig_acurve[s] > 0 ? e->trig_acurve[s] : 1;
    if (dz <= 0 && out >= 1 && curve == 1) return raw;
    double v = (raw / 32767.0 - dz) / fmax(0.01, out - dz);
    if (v <= 0) return 0;
    if (v >= 1) return 32767;
    return (int)lround(pow(v, curve) * 32767);
}
static int plain_trigger_target(const pe_engine *e, int s) {
    if (e->control_route[2 + s] == 1 || e->control_route[2 + s] == 3) return -1;
    const binding_t *b = lookup(e, PE_LT + s);
    if (!b || b->press.n < 1 || b->tap.n || b->hold.n || b->dbl.n || b->ncyc || b->lhold.n || b->sim_with >= 0 || b->turbo > 0 || b->release.n) return -1;
    int t = -1;
    for (int i = 0; i < b->press.n; i++) {
        const out_t o = b->press.o[i];
        if (o.kind != O_TRIG || (t >= 0 && o.code != t)) return -1;
        t = o.code;
    }
    return t;
}
static void update_triggers(pe_engine *e) {
    for (int t = 0; t < 2; t++) {
        int v = 0;
        if (e->trig_ref[t] > 0) {
            // Held by pulling a trigger only: as far as that trigger is pulled. Anything else holding it: all the way.
            int analog = e->trig_from[t][0] + e->trig_from[t][1];
            v = 32767;
            if (analog >= e->trig_ref[t]) {
                int a = -1;
                for (int s = 0; s < 2; s++)
                    if (e->trig_from[t][s] > 0 && (e->physical[PE_LT + s] || e->physical[PE_LT_FULL + s]) && shaped_trigger(e, s) > a) a = shaped_trigger(e, s);
                if (a > 0) v = a;
            }
        }
        for (int s = 0; s < 2; s++) if (plain_trigger_target(e, s) == t && shaped_trigger(e, s) > v) v = shaped_trigger(e, s);
        int route = e->control_route[2 + t];
        if (route == 1 || route == 2) { if (e->raw_axis[PE_AXIS_LT + t] > v) v = e->raw_axis[PE_AXIS_LT + t]; }
        // Only the full pull set: the trigger stays itself up to there (a two-stage trigger), as when nothing is set.
        else if (route == 0 && e->trig_mode[t] == 0 && !lookup(e, PE_LT + t) && v == 0) v = shaped_trigger(e, t);
        if (e->ndev) { int dv = (int)lround(fmin(1, dev_pad(e, 4 + t)) * 32767); if (dv > v) v = dv; }
        { int dv = drive_trigger(e, t); if (dv > v) v = dv; }
        emit_axis(e, PE_AXIS_LT + t, v);
    }
}
static void trigger_input(pe_engine *e, int t, double now) {
    if (e->control_route[2 + t] == 1 || e->control_route[2 + t] == 3) return;
    double v = e->raw_axis[PE_AXIS_LT + t] / 32767.0;
    int soft = PE_LT + t, full = PE_LT_FULL + t;
    bool sdown = v >= e->trig_soft[t], fdown = v >= e->trig_full[t];
    int behavior = e->trig_behavior[t];
    if (behavior == 1 || behavior == 2) {
        if (!sdown) { e->trig_started[t] = e->trig_fast[t] = false; }
        else {
            if (!e->trig_started[t]) { e->trig_started[t] = true; e->trig_at[t] = now; }
            if (fdown && now - e->trig_at[t] < e->trig_delay[t] && !e->physical[soft]) e->trig_fast[t] = true;
            sdown = !e->trig_fast[t] && now - e->trig_at[t] >= e->trig_delay[t];
            if (behavior == 2 && (sdown || e->physical[soft])) fdown = false;
        }
    } else if (behavior == 3) {
        if (v < 0.02) { e->trig_hair_seen[t] = e->trig_hair[t] = false; }
        else if (!e->trig_hair_seen[t] && sdown) {
            e->trig_hair_seen[t] = e->trig_hair[t] = true; e->trig_peak[t] = v;
        } else if (e->trig_hair_seen[t]) {
            if (e->trig_hair[t]) {
                e->trig_peak[t] = fmax(e->trig_peak[t], v);
                if (e->trig_peak[t] - v >= e->trig_distance[t]) { e->trig_hair[t] = false; e->trig_bottom[t] = v; }
            } else {
                e->trig_bottom[t] = fmin(e->trig_bottom[t], v);
                if (v - e->trig_bottom[t] >= e->trig_distance[t]) { e->trig_hair[t] = true; e->trig_peak[t] = v; }
            }
        }
        sdown = e->trig_hair[t];
    }
    // The middle input: held past `mid`, let go a little below it (so it doesn't flicker there).
    if (e->trig_mid[t] > 0) {
        int mid = PE_LT_MID + t;
        set_input(e, mid, v >= e->trig_mid[t] || (e->physical[mid] && v >= e->trig_mid[t] - 0.03), now);
    }
    // Pressing: soft pull, then full. Letting go: full, then soft.
    if (sdown && !e->physical[soft]) { e->physical[soft] = true; input_down(e, soft, now); }
    if (fdown != e->physical[full]) { e->physical[full] = fdown; if (fdown) input_down(e, full, now); else input_up(e, full, now); }
    if (!sdown && e->physical[soft]) { e->physical[soft] = false; input_up(e, soft, now); }
}

// MARK: Sticks

static void stick_shape(const stick_t *k, double x, double y, double *ox, double *oy, double *mag) {
    double m = sqrt(x * x + y * y);
    if (m <= k->dz) { *ox = *oy = 0; *mag = 0; return; }
    double r = (m - k->dz) / (k->outer - k->dz); if (r > 1) r = 1;
    *ox = x / m * r; *oy = y / m * r; *mag = r;
}
// One axis of a driving stick: its own dead zone and full point (axial, so steering never touches the throttle),
// straight in between, keeping the sign. (A trigger's own response curve doesn't apply; the game's does.)
static double drive_axis(const stick_t *k, double v) {
    double a = fabs(v);
    if (a <= k->dz) return 0;
    double r = (a - k->dz) / fmax(0.01, k->outer - k->dz); if (r > 1) r = 1;
    return v < 0 ? -r : r;
}
// How far a driving stick pulls trigger t (0 brake/left, 1 throttle/right): 0…32767.
static int drive_trigger(const pe_engine *e, int t) {
    int v = 0;
    for (int s = 0; s < 2; s++) {
        const stick_t *k = &e->stick[s];
        if (k->mode != S_DRIVE || e->control_route[s] == 1 || e->control_route[s] == 3) continue;
        double y = drive_axis(k, k->invy ? -k->y : k->y) * k->ys;
        double pull = t == 1 ? y : -y;
        if (pull > 0) { int p = (int)lround(fmin(1, pull) * 32767); if (p > v) v = p; }
    }
    return v;
}
static void update_pad_sticks(pe_engine *e) {
    double sx[2] = {0, 0}, sy[2] = {0, 0};
    for (int s = 0; s < 2; s++) {
        stick_t *k = &e->stick[s];
        if (e->control_route[s] == 1 || e->control_route[s] == 3) continue;
        if (k->mode == S_DRIVE) { sx[0] += drive_axis(k, k->x) * k->xs; continue; }
        if (k->mode != S_PAD) continue;
        double x, y, m; stick_shape(k, k->x, k->y, &x, &y, &m);
        // Anti-deadzone: any movement past this stick's own dead zone starts beyond the game's.
        if (k->anti > 0 && m > 0) { double r = k->anti + (1 - k->anti) * m; x *= r / m; y *= r / m; }
        sx[k->to] += x * k->xs; sy[k->to] += (k->invy ? -y : y) * k->ys;
    }
    sx[0] += e->gyro_stick_x * (e->gyro_out == G_LSTICK || e->gyro_out == G_WHEEL); sy[0] += e->gyro_stick_y * (e->gyro_out == G_LSTICK);
    sx[1] += e->gyro_stick_x * (e->gyro_out == G_RSTICK); sy[1] += e->gyro_stick_y * (e->gyro_out == G_RSTICK);
    for (int s = 0; s < 2; s++) {
        double dx = e->ndev ? dev_pad(e, 2 * s) : 0, dy = e->ndev ? dev_pad(e, 2 * s + 1) : 0;
        double x = fmax(-1, fmin(1, sx[s] + dx)), y = fmax(-1, fmin(1, -sy[s] + dy));
        if (e->control_route[s] == 1 || e->control_route[s] == 2) {
            double nx = e->raw_axis[2 * s] / 32767.0, ny = e->raw_axis[2 * s + 1] / 32767.0;
            if (fabs(nx) > fabs(x)) x = nx;
            if (fabs(ny) > fabs(y)) y = ny;
        }
        emit_axis(e, s ? PE_AXIS_RX : PE_AXIS_LX, (int)lround(x * 32767));
        emit_axis(e, s ? PE_AXIS_RY : PE_AXIS_LY, (int)lround(y * 32767));      // SDL: y down
    }
}
static void mouse_out(pe_engine *e, double dx, double dy) {
    if (pe_menu_mouse(e, dx, dy)) { e->m_rest_x = e->m_rest_y = 0; return; }
    e->m_rest_x += dx; e->m_rest_y += dy;
    int x = (int)e->m_rest_x, y = (int)e->m_rest_y;
    if (!x && !y) return;
    e->m_rest_x -= x; e->m_rest_y -= y;
    if (e->sink.mouse_move) e->sink.mouse_move(e->sink.ctx, x, y);
}
static double wrap180(double a) { while (a > 180) a -= 360; while (a < -180) a += 360; return a; }
static void stick_keys(pe_engine *e, stick_t *k) {
    double m = sqrt(k->x * k->x + k->y * k->y);
    bool want[4] = { false, false, false, false };
    if (m > fmax(k->dz, 0.4)) {
        double a = atan2(k->x, k->y) * 180 / M_PI;        // 0 up, 90 right
        want[0] = fabs(a) < 67.5; want[1] = fabs(a) > 112.5; want[3] = a > 22.5 && a < 157.5; want[2] = a < -22.5 && a > -157.5;
    }
    for (int i = 0; i < 4; i++) if (want[i] != (k->keys_down[i] != 0)) {
        k->keys_down[i] = want[i];
        if (k->keys[i] >= 0 && k->keys[i] < KEYS) {
            out_t o = { O_KEY, (short)k->keys[i] }; out_set(e, o, want[i]);
        }
    }
}
// The stick as four buttons (eight ways: up-right holds both), each set like any button.
// Four directions: how far direction i must be pushed (its own, or the stick's: past the dead zone, at least 0.4 for a
// press; a scrolling direction scrolls from the dead zone), its slice (its own, or 135° eight ways, 90° four ways or
// with up and down scrolling), and how far the stick at angle a (degrees clockwise from up) is from its centre.
static double dir_activation(const stick_t *k, int i) { return k->dact[i] > 0 ? k->dact[i] : k->dscroll[i] ? k->dz : fmax(k->dz, 0.4); }
static double dir_width(const stick_t *k, int i) { return k->dwidth[i] > 0 ? k->dwidth[i] : (k->four || k->vscroll) ? 90 : 135; }
static double dir_off(double a, int i) { static const double c[4] = { 0, 180, -90, 90 }; double d = fabs(a - c[i]); return d > 180 ? 360 - d : d; }
// Which directions the stick is in now (scrolling ones too): past their activation and inside their slice; four ways,
// only the one whose centre is nearest.
static void dir_active(const stick_t *k, bool in[4]) {
    double m = sqrt(k->x * k->x + k->y * k->y), a = atan2(k->x, k->y) * 180 / M_PI;
    int best = -1; double bestOff = 999;
    for (int i = 0; i < 4; i++) {
        in[i] = m > dir_activation(k, i) && dir_off(a, i) < dir_width(k, i) / 2;
        if (in[i] && dir_off(a, i) < bestOff) { bestOff = dir_off(a, i); best = i; }
    }
    if (k->four) for (int i = 0; i < 4; i++) in[i] = i == best;
}
static void stick_dirs(pe_engine *e, int s, double now) {
    stick_t *k = &e->stick[s];
    bool want[4];                                         // up, down, left, right
    dir_active(k, want);
    // A scrolling direction scrolls (sticks_continuous) and presses nothing.
    for (int i = 0; i < 4; i++) if (k->dscroll[i]) want[i] = false;
    for (int i = 0; i < 4; i++) {
        int in = PE_LS_UP + 4 * s + i;
        if (want[i] != e->physical[in]) { e->physical[in] = want[i]; if (want[i]) input_down(e, in, now); else input_up(e, in, now); }
    }
}
static void stick_flick(pe_engine *e, stick_t *k, double now) {
    double m = sqrt(k->x * k->x + k->y * k->y);
    double a = atan2(k->x, k->y) * 180 / M_PI;
    if (!k->in_flick && m >= 0.9) {
        k->in_flick = true; k->last_angle = a;
        k->flick_left = a / 360.0 * k->flick360;
        k->flick_rate = k->flicktime > 0 ? k->flick_left / k->flicktime : 0;
        if (k->flicktime <= 0) { mouse_out(e, k->flick_left, 0); k->flick_left = 0; }
        k->flicking = k->flick_left != 0;
    } else if (k->in_flick && m < 0.7) {
        k->in_flick = false; k->last_angle = NAN;
    } else if (k->in_flick && m >= 0.7) {
        double d = wrap180(a - k->last_angle);
        k->last_angle = a;
        mouse_out(e, d / 360.0 * k->flick360, 0);
    }
    (void)now;
}
static void devices_continuous(pe_engine *e, double dt) {
    double mx = 0, my = 0;
    for (int d = 1; d <= e->ndev; d++) for (int n = 0; n < PE_DEV_AXES; n++) {
        const dev_axis_t *a = &e->dev[d].ax[n];
        if (a->mode != A_MOUSE || a->v == 0) continue;
        double m = fabs(a->v), speed = a->sens * pow(m, a->power) * dt * (a->v < 0 ? -1 : 1);
        if (a->to == 1) my += speed; else mx += speed;
    }
    if (mx || my) mouse_out(e, mx, my);
}
static void sticks_continuous(pe_engine *e, double dt) {
    if (e->ndev) devices_continuous(e, dt);
    for (int s = 0; s < 2; s++) {
        stick_t *k = &e->stick[s];
        if (k->mode == S_MOUSE) {
            double x, y, m; stick_shape(k, k->x, k->y, &x, &y, &m);
            if (m >= k->edge && k->ramp > 0) k->ramp_t += dt; else k->ramp_t = 0;
            if (m > 0) {
                double boost = k->ramp > 0 ? 1 + k->ramp * fmin(1, k->ramptime > 0 ? k->ramp_t / k->ramptime : 1) : 1;
                // Left/right go by the left or right direction's speed and curve, up/down by up's or down's (each the
                // stick's own unless set), so every direction can feel different; the push's direction is kept.
                int h = x >= 0 ? 3 : 2, v = y >= 0 ? 0 : 1;
                double sh = (k->dspeed[h] > 0 ? k->dspeed[h] : k->sens) * pow(m, k->dpower[h] > 0 ? k->dpower[h] : k->power) * boost * dt;
                double sv = (k->dspeed[v] > 0 ? k->dspeed[v] : k->sens) * pow(m, k->dpower[v] > 0 ? k->dpower[v] : k->power) * boost * dt;
                mouse_out(e, x / m * sh * k->xs, -(k->invy ? -y : y) / m * sv * k->ys);
            }
        } else if (k->mode == S_SCROLL) {
            double x, y, m; stick_shape(k, k->x, k->y, &x, &y, &m);
            if (m > 0) {
                int v = y >= 0 ? 0 : 1;
                e->scroll_rest += (k->invy ? -y : y) / m * (k->dspeed[v] > 0 ? k->dspeed[v] : k->sens) * pow(m, k->dpower[v] > 0 ? k->dpower[v] : k->power) * dt;
                int n = (int)e->scroll_rest;
                if (n) { e->scroll_rest -= n; if (e->sink.wheel) e->sink.wheel(e->sink.ctx, n); }
            }
        } else if (k->mode == S_DIRS) {
            // Scrolling directions: faster the further past their activation, up to their speed (lines a second).
            bool in[4]; dir_active(k, in);
            double r = sqrt(k->x * k->x + k->y * k->y);
            for (int i = 0; i < 4; i++) {
                if (!k->dscroll[i] || !in[i] || r <= 0) continue;
                double act = dir_activation(k, i), span = fmax(0.02, k->outer - act);
                double push = fmin(1, (r - act) / span);
                if (push <= 0) continue;
                double amount = (k->dspeed[i] > 0 ? k->dspeed[i] : k->sens) * pow(push, k->dpower[i] > 0 ? k->dpower[i] : k->power) * dt;
                if (i < 2) e->scroll_rest += (k->invy ? -k->y : k->y) / r * amount;
                else e->hscroll_rest += k->x / r * amount;
            }
            int n = (int)e->scroll_rest;
            if (n) { e->scroll_rest -= n; if (e->sink.wheel) e->sink.wheel(e->sink.ctx, n); }
            int hn = (int)e->hscroll_rest;
            if (hn) { e->hscroll_rest -= hn; if (e->sink.hwheel) e->sink.hwheel(e->sink.ctx, hn); }
        } else if (k->mode == S_FLICK && k->flicking) {
            double step = k->flick_rate * dt;
            if (fabs(step) >= fabs(k->flick_left)) { step = k->flick_left; k->flicking = false; }
            k->flick_left -= step;
            mouse_out(e, step, 0);
        }
    }
}

void pe_axis(pe_engine *e, int axis, int value, double now) {
    if (!e || axis < 0 || axis >= PE_AXES) return;
    pe_tick(e, now);
    e->raw_axis[axis] = value;
    if (axis == PE_AXIS_LT || axis == PE_AXIS_RT) { int t = axis - PE_AXIS_LT; trigger_input(e, t, now); update_triggers(e); return; }
    int s = axis >= PE_AXIS_RX;
    stick_t *k = &e->stick[s];
    if (e->control_route[s] == 1 || e->control_route[s] == 3) { k->x = k->y = 0; update_pad_sticks(e); return; }
    k->x = e->raw_axis[s ? PE_AXIS_RX : PE_AXIS_LX] / 32767.0;
    k->y = -e->raw_axis[s ? PE_AXIS_RY : PE_AXIS_LY] / 32767.0;       // y up
    // Moves only while touched: centred while the thumb is off it, so a drifting stick does nothing. Only once
    // this stick has reported a touch, so a controller without stick sensors is never left unable to move it.
    if (k->touchonly && e->stick_touch_seen[s] && !e->physical[s ? PE_RS_TOUCH : PE_LS_TOUCH]) k->x = k->y = 0;
    // Its outer ring: held past `ring`, let go a little inside it (so it doesn't flicker at the edge).
    {
        int ring = s ? PE_RS_RING : PE_LS_RING;
        double m = sqrt(k->x * k->x + k->y * k->y), at = k->ring > 0 ? k->ring : 0.9;
        bool menu = e->menu_open >= 0 && e->menus[e->menu_open].stick == s;
        set_input(e, ring, !menu && (m >= at || (e->physical[ring] && m >= at - 0.05)), now);
        if (!menu) stick_flicks(e, s, k->x, k->y, now);
    }
    // A radial menu is open on this stick: the stick points at a slice and does nothing else.
    if (e->menu_open >= 0 && e->menus[e->menu_open].stick == s) {
        const menu_t *mn = &e->menus[e->menu_open];
        if (mn->n > 0 && sqrt(k->x * k->x + k->y * k->y) > 0.5) {
            int sel = menu_pick(mn, k->x, k->y);
            if (sel != e->menu_sel) { e->menu_sel = sel; if (e->sink.menu) e->sink.menu(e->sink.ctx, e->menu_open, sel); }
        }
        k->x = k->y = 0;
    }
    if (k->mode == S_KEYS) stick_keys(e, k);
    else if (k->mode == S_DIRS) stick_dirs(e, s, now);
    else if (k->mode == S_FLICK) stick_flick(e, k, now);
    update_pad_sticks(e);
    if (k->mode == S_DRIVE) update_triggers(e);
}

// MARK: Gyro

static bool gyro_enabled(const pe_engine *e) {
    if (e->control_route[4] == 1 || e->control_route[4] == 3) return false;
    if (e->gyro_off_holds > 0) return false;
    // A radial menu picked by mouse/gyro direction is asking for the gyro, even when it's normally only on
    // while a pad is touched or a button held.
    if (e->menu_open >= 0 && e->menus[e->menu_open].stick == 2) return true;
    if (e->gyro_touch_required) return e->gyro_touched;
    if (e->gyro_on_holds > 0) return true;
    return e->gyro_default != e->gyro_toggled;
}
void pe_gyro_touch(pe_engine *e, bool required, bool touched) {
    if (!e || (e->gyro_touch_required == required && e->gyro_touched == touched)) return;
    e->gyro_touch_required = required; e->gyro_touched = touched;
    e->last_gyro = 0; e->eu_init = false;
    memset(e->smooth_buf, 0, sizeof e->smooth_buf); e->smooth_i = 0;
    e->m_rest_x = e->m_rest_y = 0;
    e->gyro_stick_x = e->gyro_stick_y = 0;
    update_pad_sticks(e); report_state(e);
}

// MARK: Calibration
// The gyro reads a little even lying still (its drift), and the drift changes as the controller warms up.
// - Put down, it's measured for 1.5 s (after half a second of stillness, once per time it's put down; once
//   there is a resting reading, after a second and only if the readings stayed within `TABLE_RANGE`).
// - Asked for, for 2 s from now; moving it starts the measurement over.
// - Not moved for 5 s, in the hand or put down, the average of those 5 s is the new resting reading, and again
//   for every further 5 s (quiet tracking). A hand is never as still as a table: a recorded hand-held Steam
//   Controller's 2 s averages wandered about 1 degree/s from the true drift (November 2026), so a short
//   measurement in the hand would add drift; 5 s whose half-second averages agree within `QUIET_SPREAD` did not.
// Automatic measurements are silent unless they corrected a drift of `CAL_NOTICE` degrees/s or more.
#define QUIET_TIME 5.0
#define QUIET_BLOCK 0.5
#define QUIET_SPREAD 1.2      // degrees/s between the half-second averages of one stretch, on any axis
#define QUIET_BAND 5.0        // a reading this far from the stretch's average ends it
#define QUIET_OFF 8.0         // drift is never this large: a steady reading beyond it is a turn
#define QUIET_TIP 0.99939     // cos 2°: gravity moved this much across the controller, so it was turned
#define CAL_NOTICE 1.0
// A slow steady turn that doesn't tip the controller (panning flat, at a few degrees a second) passes every quiet
// test, so a correction this large or more (degrees/s) is only taken when the next stretch, with no movement in
// between, agrees within QUIET_AGREE: 10 s at one steady speed, which aiming rarely is ("it recalibrates when it
// doesn't need to", November 26, 2026). Smaller ones (warming up) still take one stretch.
#define QUIET_BIG 0.75
#define QUIET_AGREE 0.5
#define TABLE_RANGE 1.0       // degrees/s between the lowest and highest reading of a quick measurement
static void cal_report(pe_engine *e, float p) {
    if (p >= 0 && p < 1 && p - e->cal_shown < 0.05 && p >= e->cal_shown) return;
    e->cal_shown = p;
    if (e->sink.calibration) e->sink.calibration(e->sink.ctx, p);
}
void pe_calibrate(pe_engine *e, double now) {
    if (!e) return;
    e->cal_manual = true; e->q_pending_set = false;
    e->cal_mode = 2; e->cal_start = now; e->cal_n = 0; e->cal_sum[0] = e->cal_sum[1] = e->cal_sum[2] = 0;
    e->cal_shown = -1; cal_report(e, 0);
}
static void quiet_restart(pe_engine *e) { e->q_start = 0; }
/// Quiet tracking. `d`: the change from the last reading (all axes).
static void quiet_sample(pe_engine *e, double x, double y, double z, double d, double now) {
    if (!e->g_autocal || e->cal_mode == 2) { quiet_restart(e); return; }
    double v[3] = { x, y, z }, cal[3] = { e->cal_x, e->cal_y, e->cal_z };
    bool up_now = e->acc_init && now - e->acc_at >= 0 && now - e->acc_at < 0.2;
    bool ok = d < 6;
    for (int k = 0; k < 3 && ok; k++) ok = fabs(v[k] - cal[k]) < QUIET_OFF;
    if (ok && e->q_start > 0) {
        if (now - e->q_last > 0.1 || now < e->q_last) ok = false;
        if (e->q_n >= 20) for (int k = 0; k < 3 && ok; k++) ok = fabs(v[k] - e->q_sum[k] / e->q_n) < QUIET_BAND;
        if (ok && e->q_has_up && up_now)
            ok = e->q_up[0] * e->acc_up[0] + e->q_up[1] * e->acc_up[1] + e->q_up[2] * e->acc_up[2] >= QUIET_TIP;
    }
    if (!ok) { e->q_pending_set = false; quiet_restart(e); return; }
    if (e->q_start <= 0) {
        e->q_start = e->q_block_start = now; e->q_n = e->q_block_n = 0;
        for (int k = 0; k < 3; k++) { e->q_sum[k] = e->q_block[k] = 0; e->q_lo[k] = 1e9; e->q_hi[k] = -1e9; e->q_up[k] = e->acc_up[k]; }
        e->q_has_up = up_now;
    }
    e->q_last = now; e->q_n++; e->q_block_n++;
    for (int k = 0; k < 3; k++) { e->q_sum[k] += v[k]; e->q_block[k] += v[k]; }
    if (now - e->q_block_start >= QUIET_BLOCK && e->q_block_n >= 10) {
        for (int k = 0; k < 3; k++) {
            double m = e->q_block[k] / e->q_block_n;
            if (m < e->q_lo[k]) e->q_lo[k] = m;
            if (m > e->q_hi[k]) e->q_hi[k] = m;
            e->q_block[k] = 0;
        }
        e->q_block_start = now; e->q_block_n = 0;
    }
    if (now - e->q_start < QUIET_TIME) return;
    bool steady = e->q_n >= 100;
    for (int k = 0; k < 3 && steady; k++) steady = e->q_hi[k] - e->q_lo[k] < QUIET_SPREAD;
    if (steady && e->cal_mode == 0) {
        double n[3] = { e->q_sum[0] / e->q_n, e->q_sum[1] / e->q_n, e->q_sum[2] / e->q_n };
        double change = sqrt((n[0] - cal[0]) * (n[0] - cal[0]) + (n[1] - cal[1]) * (n[1] - cal[1]) + (n[2] - cal[2]) * (n[2] - cal[2]));
        bool first = !e->cal_have;
        if (!first && change >= QUIET_BIG) {
            double p[3] = { n[0] - e->q_pending[0], n[1] - e->q_pending[1], n[2] - e->q_pending[2] };
            if (!e->q_pending_set || sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2]) >= QUIET_AGREE) {
                e->q_pending[0] = n[0]; e->q_pending[1] = n[1]; e->q_pending[2] = n[2]; e->q_pending_set = true;
                quiet_restart(e); return;
            }
        }
        e->q_pending_set = false;
        e->cal_x = n[0]; e->cal_y = n[1]; e->cal_z = n[2]; e->cal_have = true; e->cal_last = now;
        e->cal_manual = false;
        if (change >= CAL_NOTICE || first) { e->cal_shown = -1; cal_report(e, 1); }
    }
    quiet_restart(e);
}
static void calibration_sample(pe_engine *e, double x, double y, double z, double now) {
    // Still: hardly changing from one reading to the next, and not far off what it reads at rest.
    double d = fabs(x - e->cal_prev[0]) + fabs(y - e->cal_prev[1]) + fabs(z - e->cal_prev[2]);
    double off = sqrt((x - e->cal_x) * (x - e->cal_x) + (y - e->cal_y) * (y - e->cal_y) + (z - e->cal_z) * (z - e->cal_z));
    e->cal_prev[0] = x; e->cal_prev[1] = y; e->cal_prev[2] = z;
    quiet_sample(e, x, y, z, d, now);
    // Still: hardly changing between readings, and within normal drift. (Requiring readings close to the
    // last measurement locked in a bad first measurement as permanent drift.)
    bool still = e->cal_mode == 2 ? d < 6 && off < 40 : d < 1.0 && off < 8;
    if (still) { if (!e->still_since) { e->still_since = now; e->cal_done = false; } }
    else { e->still_since = 0; }
    // The quick measurement (put down). It used to repeat every 30 s on this test alone, and a calm hand
    // passes for "put down" for a second or two: its 1.5 s average then replaced a good reading with one about
    // 1 degree/s off ("it loses its calibration randomly", November 13, 2026). Once there is a resting reading
    // it now replaces it only if the readings stayed within `TABLE_RANGE` throughout, which a hand doesn't
    // manage (the calmest recorded 2 s in the hand spanned 1.6–2 degrees/s per axis); otherwise quiet tracking
    // corrects it after its 5 s.
    bool due = !e->cal_have || now - e->cal_last >= 5 || now < e->cal_last;
    if (e->cal_mode == 0 && e->g_autocal && still && !e->cal_done && due && now - e->still_since > (e->cal_have ? 1.0 : 0.5)) {
        e->cal_manual = false;
        e->cal_mode = 1; e->cal_start = now; e->cal_n = 0; e->cal_sum[0] = e->cal_sum[1] = e->cal_sum[2] = 0; e->cal_shown = -1;
        e->cal_has_up = e->acc_init && now - e->acc_at >= 0 && now - e->acc_at < 0.2;
        for (int k = 0; k < 3; k++) e->cal_up[k] = e->acc_up[k];
    }
    if (!e->cal_mode) return;
    if (!still) {
        if (e->cal_mode == 1) { e->cal_mode = 0; return; }                 // automatic: given up silently
        e->cal_start = now; e->cal_n = 0; e->cal_sum[0] = e->cal_sum[1] = e->cal_sum[2] = 0;     // asked for: start over
        e->cal_shown = -1; cal_report(e, -1); cal_report(e, 0);
        return;
    }
    {
        double v[3] = { x, y, z };
        for (int k = 0; k < 3; k++) {
            if (!e->cal_n || v[k] < e->cal_lo[k]) e->cal_lo[k] = v[k];
            if (!e->cal_n || v[k] > e->cal_hi[k]) e->cal_hi[k] = v[k];
        }
    }
    e->cal_sum[0] += x; e->cal_sum[1] += y; e->cal_sum[2] += z; e->cal_n++;
    double span = e->cal_mode == 2 ? 2.0 : 1.5, p = (now - e->cal_start) / span;
    if (p >= 1 && e->cal_n >= 20) {
        double nx = e->cal_sum[0] / e->cal_n, ny = e->cal_sum[1] / e->cal_n, nz = e->cal_sum[2] / e->cal_n;
        double change = sqrt((nx - e->cal_x) * (nx - e->cal_x) + (ny - e->cal_y) * (ny - e->cal_y) + (nz - e->cal_z) * (nz - e->cal_z));
        bool automatic = e->cal_mode == 1, first = !e->cal_have;
        e->cal_mode = 0; e->cal_done = true;
        if (automatic && !first) {
            for (int k = 0; k < 3; k++) if (e->cal_hi[k] - e->cal_lo[k] >= TABLE_RANGE) return;   // a hand: left to quiet tracking
            if (e->cal_has_up && e->acc_init && now - e->acc_at < 0.2
                && e->cal_up[0] * e->acc_up[0] + e->cal_up[1] * e->acc_up[1] + e->cal_up[2] * e->acc_up[2] < QUIET_TIP) return;   // tipped
        }
        e->cal_last = now;
        e->cal_x = nx; e->cal_y = ny; e->cal_z = nz; e->cal_have = true;
        quiet_restart(e);
        if (!automatic || first || change >= CAL_NOTICE) { e->cal_shown = -1; cal_report(e, 1); }
    } else if (e->cal_mode == 2) cal_report(e, (float)fmin(p, 0.99));
}

// MARK: Steering wheel

/// How far the controller is turned like a steering wheel, in degrees, right +: how far its right side has dropped
/// below level, from which way is up in its own terms. The same however it's held: flat, tipped up towards you, or
/// upright like a wheel.
double pe_wheel_angle(const double up[3]) {
    return atan2(-up[0], sqrt(up[1] * up[1] + up[2] * up[2])) * 180 / M_PI;
}

static void wheel_out(pe_engine *e) {
    double sx = 0;
    if (e->wh_init && gyro_enabled(e)) {
        double a = pe_wheel_angle(e->wh_up);
        if (e->g_invx) a = -a;
        double past = fabs(a) - e->g_wheeldead;
        if (past > 0) { double r = past / fmax(1, e->g_wheel - e->g_wheeldead); sx = copysign(r > 1 ? 1 : r, a); }
    }
    if (sx != e->gyro_stick_x || e->gyro_stick_y != 0) { e->gyro_stick_x = sx; e->gyro_stick_y = 0; update_pad_sticks(e); }
}

static void wheel_normalize(double u[3]) {
    double n = sqrt(u[0] * u[0] + u[1] * u[1] + u[2] * u[2]);
    if (n > 1e-6) { u[0] /= n; u[1] /= n; u[2] /= n; }
}

/// The gyro (degrees per second) turns "up" the other way, in the controller's terms: quick and smooth.
static void wheel_gyro(pe_engine *e, double x, double y, double z, double dt) {
    if (e->wh_init && dt > 0) {
        double w[3] = { x * M_PI / 180 * dt, y * M_PI / 180 * dt, z * M_PI / 180 * dt }, *u = e->wh_up;
        double c[3] = { w[1] * u[2] - w[2] * u[1], w[2] * u[0] - w[0] * u[2], w[0] * u[1] - w[1] * u[0] };
        for (int k = 0; k < 3; k++) u[k] -= c[k];
        wheel_normalize(u);
    }
    wheel_out(e);
}

/// Gravity keeps "up" true (a gyro alone drifts), trusted only near 1 g (not while the controller is shaken).
static void wheel_gravity(pe_engine *e, double ux, double uy, double uz, double g) {
    double u[3] = { ux, uy, uz };
    if (!e->wh_init) { for (int k = 0; k < 3; k++) e->wh_up[k] = u[k]; e->wh_init = true; }
    else if (g > 0.85 && g < 1.15) { for (int k = 0; k < 3; k++) e->wh_up[k] += (u[k] - e->wh_up[k]) * 0.02; wheel_normalize(e->wh_up); }
    wheel_out(e);
}

void pe_gyro(pe_engine *e, float gx, float gy, float gz, double now) {
    if (!e || e->gyro_out == G_OFF || e->control_route[4] == 1 || e->control_route[4] == 3) return;
    pe_tick(e, now);
    double dt = e->last_gyro > 0 ? now - e->last_gyro : 0;
    e->last_gyro = now;
    if (dt <= 0 || dt > 0.1) dt = 0;
    double x = gx * 180 / M_PI, y = gy * 180 / M_PI, z = gz * 180 / M_PI;     // degrees per second
    calibration_sample(e, x, y, z, now);
    x -= e->cal_x; y -= e->cal_y; z -= e->cal_z;
    // A controller lying still still reads a little: below the sensor's noise nothing moves.
    if (fabs(x) < 0.4) x = 0;
    if (fabs(y) < 0.4) y = 0;
    if (fabs(z) < 0.4) z = 0;
    if (e->gyro_out == G_WHEEL) { wheel_gyro(e, x, y, z, dt); return; }
    // Right-handed axes (x right, y out of the face, z towards the player), counter-clockwise positive: turning
    // right is −y, tilting right is −z — the same sign, so "both" adds them. Left is +.
    double yaw = y * e->g_yw + z * e->g_rw;
    if (e->g_world && e->up_init) {
        // Turning about gravity: the same left/right however the controller is tipped or rolled in the hand.
        double n = sqrt(e->up[0] * e->up[0] + e->up[1] * e->up[1] + e->up[2] * e->up[2]);
        if (n > 0.5) yaw = (x * e->up[0] + y * e->up[1] + z * e->up[2]) / n * (e->g_yw > 0 ? e->g_yw : 1);
    }
    double ox = -yaw, oy = -x;                       // right +, down + (mouse)
    e->g_last_speed = sqrt(ox * ox + oy * oy);
    // One Euro filter: strong smoothing when turning slowly (steady aim), little when fast (no lag on flicks).
    if (e->g_euro && dt > 0) {
        double v[2] = { ox, oy };
        for (int c = 0; c < 2; c++) {
            if (!e->eu_init) { e->eu_x[c] = v[c]; e->eu_dx[c] = 0; e->eu_prev[c] = v[c]; continue; }
            double dtau = 1 / (2 * M_PI * 1.0), ad = 1 / (1 + dtau / dt);
            double d = (v[c] - e->eu_prev[c]) / dt; e->eu_prev[c] = v[c];
            e->eu_dx[c] += ad * (d - e->eu_dx[c]);
            double cut = e->g_mincut + e->g_beta * fabs(e->eu_dx[c]);
            double tau = 1 / (2 * M_PI * fmax(cut, 0.01)), a = 1 / (1 + tau / dt);
            e->eu_x[c] += a * (v[c] - e->eu_x[c]);
            v[c] = e->eu_x[c];
        }
        e->eu_init = true;
        ox = v[0]; oy = v[1];
    }
    if (e->g_invx) ox = -ox;
    if (e->g_invy) oy = -oy;
    double mag = sqrt(ox * ox + oy * oy);
    // Smoothing for small movements (steadier aim), full response for big ones.
    if (e->g_smooth > 0) {
        e->smooth_buf[e->smooth_i][0] = ox; e->smooth_buf[e->smooth_i][1] = oy; e->smooth_i = (e->smooth_i + 1) % 16;
        double ax = 0, ay = 0; for (int i = 0; i < 16; i++) { ax += e->smooth_buf[i][0]; ay += e->smooth_buf[i][1]; }
        ax /= 16; ay /= 16;
        double w = mag >= 2 * e->g_smooth ? 1 : mag <= e->g_smooth ? 0 : (mag - e->g_smooth) / e->g_smooth;
        ox = ox * w + ax * (1 - w); oy = oy * w + ay * (1 - w);
        mag = sqrt(ox * ox + oy * oy);
    }
    // Tightening: very small movements are hand shake, scale them down.
    if (e->g_tight > 0 && mag < e->g_tight && mag > 0) { double f = mag / e->g_tight; ox *= f; oy *= f; mag *= f; }
    e->g_last_out = mag; e->g_last_sens = gyro_sens(e, mag);
    bool on = gyro_enabled(e);
    if (on && dt > 0 && e->menu_open >= 0 && e->menus[e->menu_open].stick == 2) {
        // Picking a radial menu slice: about ten counts per degree turned, whatever the gyro normally does.
        pe_menu_mouse(e, ox * dt * 10, oy * dt * 10);
        return;
    }
    if (e->gyro_out == G_MOUSE) {
        if (!on || dt == 0) return;
        double sens = gyro_sens(e, mag);
        mouse_out(e, ox * sens * dt * e->g_xs, oy * sens * dt * e->g_ys);
    } else if (e->gyro_out == G_SCROLL) {
        if (!on || dt == 0) return;
        // Tipping the controller back scrolls up, forward scrolls down.
        e->gscroll_rest += -oy * dt * e->g_scrollrate * e->g_ys;
        int n = (int)e->gscroll_rest;
        if (n) { e->gscroll_rest -= n; if (e->sink.wheel) e->sink.wheel(e->sink.ctx, n); }
    } else {
        double sx = 0, sy = 0;
        if (on && mag > 0) {
            double r = mag / e->g_stickfull; if (r > 1) r = 1;
            if (e->g_stickpow != 1) r = pow(r, e->g_stickpow);      // the curve: above 1 gentler at first, below 1 quicker
            double out = e->g_stickmin + (1 - e->g_stickmin) * r;
            sx = ox / mag * out * (mag > 0.5) * e->g_xs; sy = -oy / mag * out * (mag > 0.5) * e->g_ys;
        }
        e->gyro_stick_x = sx; e->gyro_stick_y = sy;
        update_pad_sticks(e);
    }
}

// MARK: Timers

void pe_tick(pe_engine *e, double now) {
    if (!e) return;
    double dt = e->last_tick > 0 ? now - e->last_tick : 0;
    if (dt > 0.1) dt = 0.1;
    if (dt > 0) sticks_continuous(e, dt);
    e->last_tick = now;
    for (int t = 0; t < 2; t++) if (e->trig_behavior[t] == 1 || e->trig_behavior[t] == 2) trigger_input(e, t, now);
    bool again = true;
    while (again) {
        again = false;
        for (int i = 0; i < e->ntimers; i++) {
            if (e->timers[i].at > now) continue;
            timer_t_ t = e->timers[i];
            e->timers[i] = e->timers[--e->ntimers];
            again = true;
            press_t *p = t.kind == T_RELEASE_OUTS || t.kind == T_MACRO ? NULL : &e->press[t.a];
            int old_origin = e->current_input;
            e->current_input = t.kind == T_RELEASE_OUTS ? -1 : t.kind == T_MACRO ? e->macro_owner[t.a] : t.a;
            switch (t.kind) {
            case T_RELEASE_OUTS: outs_set(e, &e->pulse_store[t.a], false); break;
            case T_HOLD:
                if (p->phase == P_WAIT_HOLD) {
                    p->phase = P_HOLDING;
                    outs_set(e, &p->active, false);
                    p->active = p->b->hold;
                    outs_set(e, &p->b->hold, true);
                    if (p->b->lhold.n) timer_add(e, p->since + p->b->long_time, T_LONG, t.a, 0);
                }
                break;
            case T_LONG:      // held longer still: the long hold, in place of the hold
                if (p->phase == P_HOLDING && p->b && p->b->lhold.n) {
                    p->phase = P_LONG;
                    outs_set(e, &p->active, false);
                    p->active = p->b->lhold;
                    outs_set(e, &p->b->lhold, true);
                }
                break;
            case T_DOUBLE_WAIT:
                if (p->phase == P_WAIT_DOUBLE) {
                    p->phase = P_IDLE;
                    if (p->b->tap.n && !p->b->instant) pulse(e, &p->b->tap, t.at);
                    else if (!p->b->tap.n && !p->b->press.n && e->physical[t.a]) begin_press(e, t.a, NULL, t.at);
                }
                break;
            case T_TURBO:
                if (p->phase == P_PRESS && p->b && p->b->turbo > 0) {
                    bool down = t.b == 0;
                    outs_set(e, &p->active, down);
                    p->turbo_off = !down;
                    timer_add(e, t.at + p->b->turbo / 2, T_TURBO, t.a, down ? 1 : 0);
                }
                break;
            case T_SIM_WAIT:
                if (p->phase == P_SIM_PENDING) { p->phase = P_IDLE; begin_press(e, t.a, p->b, t.at); }
                break;
            case T_MACRO: run_macro(e, t.a, t.at); break;
            case T_INPUT_UP: set_input(e, t.a, false, t.at); break;
            }
            e->current_input = old_origin;
            break;
        }
    }
}

double pe_next_deadline(const pe_engine *e) {
    if (!e) return 0;
    double d = 0;
    for (int i = 0; i < e->ntimers; i++) if (!d || e->timers[i].at < d) d = e->timers[i].at;
    bool continuous = false;
    for (int t = 0; t < 2; t++) if (e->trig_started[t] && !e->trig_fast[t] && !e->physical[PE_LT + t] && (e->trig_behavior[t] == 1 || e->trig_behavior[t] == 2)) {
        double at = e->trig_at[t] + e->trig_delay[t]; if (!d || at < d) d = at;
    }
    for (int s = 0; s < 2; s++) {
        const stick_t *k = &e->stick[s];
        if (k->mode == S_MOUSE && sqrt(k->x * k->x + k->y * k->y) > k->dz) continuous = true;
        if (k->mode == S_FLICK && k->flicking) continuous = true;
        if (k->mode == S_SCROLL && sqrt(k->x * k->x + k->y * k->y) > k->dz) continuous = true;
        if (k->mode == S_DIRS && (k->dscroll[0] || k->dscroll[1] || k->dscroll[2] || k->dscroll[3]) && sqrt(k->x * k->x + k->y * k->y) > k->dz) continuous = true;
    }
    for (int dv = 1; dv <= e->ndev; dv++) for (int n = 0; n < PE_DEV_AXES; n++)
        if (e->dev[dv].ax[n].mode == A_MOUSE && e->dev[dv].ax[n].v != 0) continuous = true;
    if (continuous) { double c = e->last_tick + 0.004; if (!d || c < d) d = c; }
    return d;
}

static void close_menu_without_action(pe_engine *e) {
    if (e->menu_open < 0) return;
    int menu = e->menu_open; e->menu_open = e->menu_sel = -1;
    if (e->sink.menu) e->sink.menu(e->sink.ctx, menu, -2);
}
static void release_all(pe_engine *e, double now, bool report);
void pe_release_all(pe_engine *e, double now) { release_all(e, now, true); }

// `report` false: the caller restores layer and gyro state afterwards and reports once, so the
// sink never sees the momentary "back to base" (it buzzed the controller on every window switch).
static void release_all(pe_engine *e, double now, bool report) {
    if (!e || e->releasing) return;
    e->releasing = true;
    e->gyro_touched = false;
    memset(e->menu_consumed,0,sizeof e->menu_consumed);
    close_menu_without_action(e);
    memset(e->raw_axis, 0, sizeof e->raw_axis);
    memset(e->trig_started, 0, sizeof e->trig_started); memset(e->trig_fast, 0, sizeof e->trig_fast);
    memset(e->trig_hair, 0, sizeof e->trig_hair); memset(e->trig_hair_seen, 0, sizeof e->trig_hair_seen);
    for (int s = 0; s < 2; s++) e->stick[s].x = e->stick[s].y = 0;
    for (int d = 1; d <= PE_MAX_DEVICES; d++) for (int a = 0; a < PE_DEV_AXES; a++) e->dev[d].ax[a].v = 0;
    for (int i = 0; i < PE_ALL_INPUTS; i++) if (e->physical[i] || e->press[i].phase != P_IDLE) {
        e->physical[i] = false;
        press_t *p = &e->press[i];
        int t = p->passthrough ? pass_target(e, i) : -1;
        if (t >= 0) { out_t o = { O_PAD, (short)t }; out_set(e, o, false); }
        else if (!p->turbo_off) outs_set(e, &p->active, false);
        p->active.n = 0; p->phase = P_IDLE; p->passthrough = false;
    }
    for (int i = 0; i < e->ntimers; i++) if (e->timers[i].kind == T_RELEASE_OUTS) outs_set(e, &e->pulse_store[e->timers[i].a], false);
    e->ntimers = 0;
    for (int m = 0; m < MAX_MACROS; m++) if (e->macro_run[m]) { for (int i = e->macro_held[m].n - 1; i >= 0; i--) out_set(e, e->macro_held[m].o[i], false); e->macro_held[m].n = 0; e->macro_run[m] = false; }
    if (e->menu_open >= 0) { int n = e->menu_open; e->menu_open = -1; e->menu_sel = -1; if (e->sink.menu) e->sink.menu(e->sink.ctx, n, -2); }
    e->f_down[0] = e->f_down[1] = false; e->touch_zone = -1; e->touch_click_in = -1; e->nhist = 0;
    for (int s = 0; s < 2; s++) { stick_t *k = &e->stick[s]; k->x = k->y = 0; if (k->mode == S_KEYS) stick_keys(e, k); k->in_flick = k->flicking = false; }
    for (int a = 0; a < PE_AXES; a++) e->raw_axis[a] = 0;
    e->gyro_stick_x = e->gyro_stick_y = 0;
    for (int d = 1; d <= PE_MAX_DEVICES; d++) { e->dev[d].hat = 0; for (int n = 0; n < PE_DEV_AXES; n++) { e->dev[d].ax[n].v = 0; e->dev[d].ax[n].pos = e->dev[d].ax[n].neg = false; } }
    for (int b = 0; b < PE_PAD_BUTTONS; b++) if (e->pad_ref[b]) { e->pad_ref[b] = 1; out_t o = { O_PAD, (short)b }; out_set(e, o, false); }
    for (int k = 0; k < KEYS; k++) if (e->key_ref[k]) { e->key_ref[k] = 1; out_t o = { O_KEY, (short)k }; out_set(e, o, false); }
    for (int m = 0; m < PE_MOUSE_BUTTONS; m++) if (e->mouse_ref[m]) { e->mouse_ref[m] = 1; out_t o = { O_MOUSE, (short)m }; out_set(e, o, false); }
    e->trig_ref[0] = e->trig_ref[1] = 0;
    memset(e->trig_from, 0, sizeof e->trig_from);
    memset(e->layer_holds, 0, sizeof e->layer_holds);
    memset(e->route_down, 0, sizeof e->route_down);
    memset(e->key_toggle, 0, sizeof e->key_toggle);
    memset(e->mouse_toggle, 0, sizeof e->mouse_toggle);
    memset(e->pad_toggle, 0, sizeof e->pad_toggle);
    memset(e->trig_toggle, 0, sizeof e->trig_toggle);
    memset(e->layer_toggled, 0, sizeof e->layer_toggled);
    e->gyro_on_holds = e->gyro_off_holds = 0;
    e->gyro_toggled = false; e->gyro_toggle_owner = -1;
    apply_layers(e);
    update_triggers(e);
    update_pad_sticks(e);
    if (report) report_state(e);
    (void)now;
    memset(e->press, 0, sizeof e->press); memset(e->physical, 0, sizeof e->physical); e->ntimers = 0;
    e->releasing = false;
}

void pe_release_outputs(pe_engine *e, double now) {
    if (!e) return;
    bool layers[MAX_LAYERS], gyro = e->gyro_toggled; int owners[MAX_LAYERS], gyro_owner = e->gyro_toggle_owner;
    memcpy(layers, e->layer_toggled, sizeof layers); memcpy(owners, e->layer_toggle_owner, sizeof owners);
    release_all(e, now, false);
    memcpy(e->layer_toggled, layers, sizeof layers); memcpy(e->layer_toggle_owner, owners, sizeof owners);
    e->gyro_toggled = gyro; e->gyro_toggle_owner = gyro_owner;
    apply_layers(e); report_state(e);
}

// MARK: Extra devices

static void dev_input(pe_engine *e, int in, bool down, double now) { set_input(e, in, down, now); }
void pe_dev_button(pe_engine *e, int slot, int button, bool down, double now) {
    if (!e || slot < 1 || slot > PE_MAX_DEVICES || button < 0 || button >= PE_DEV_BUTTONS) return;
    pe_tick(e, now);
    dev_input(e, dev_in(slot, button), down, now);
}
void pe_dev_hat(pe_engine *e, int slot, int bits, double now) {
    if (!e || slot < 1 || slot > PE_MAX_DEVICES) return;
    pe_tick(e, now);
    e->dev[slot].hat = bits;
    static const int bit[4] = { PE_HAT_UP, PE_HAT_RIGHT, PE_HAT_DOWN, PE_HAT_LEFT };
    // Let go first, then press (sliding from up to right releases up before right goes down).
    for (int h = 0; h < 4; h++) if (!(bits & bit[h])) dev_input(e, dev_in(slot, K_HAT + h), false, now);
    for (int h = 0; h < 4; h++) if (bits & bit[h]) dev_input(e, dev_in(slot, K_HAT + h), true, now);
}
void pe_dev_axis(pe_engine *e, int slot, int axis, int value, double now) {
    if (!e || slot < 1 || slot > PE_MAX_DEVICES || axis < 0 || axis >= PE_DEV_AXES) return;
    pe_tick(e, now);
    dev_axis_t *a = &e->dev[slot].ax[axis];
    double v = fmax(-1, fmin(1, value / 32767.0));
    if (a->inv) v = -v;
    if (a->half) v = (v + 1) / 2;
    double m = fabs(v);
    v = m <= a->dz ? 0 : (v < 0 ? -1 : 1) * fmin(1, (m - a->dz) / (1 - a->dz));
    a->v = v;
    // Past the press point counts as a button press (a little lower to let go, so it doesn't flicker).
    double on = a->press, off = a->press * 0.8;
    bool pos = a->pos ? v > off : v >= on, neg = a->half ? false : a->neg ? v < -off : v <= -on;
    if (pos != a->pos) { a->pos = pos; dev_input(e, dev_in(slot, K_AXIS + 2 * axis), pos, now); }
    if (neg != a->neg) { a->neg = neg; dev_input(e, dev_in(slot, K_AXIS + 2 * axis + 1), neg, now); }
    if (a->mode == A_PAD) { if (a->to >= 4) update_triggers(e); else update_pad_sticks(e); }
}
int pe_device_count(const pe_engine *e) { return e ? e->ndev : 0; }
bool pe_device_info(const pe_engine *e, int slot, int *vendor, int *product, int *nth, bool *gamepad, bool *joined) {
    if (!e || slot < 1 || slot > PE_MAX_DEVICES || !e->dev[slot].set) return false;
    const device_t *v = &e->dev[slot];
    if (vendor) *vendor = v->vendor;
    if (product) *product = v->product;
    if (nth) *nth = v->nth;
    if (gamepad) *gamepad = v->gamepad;
    if (joined) *joined = v->join;
    return true;
}
static bool bound_anywhere(const pe_engine *e, int in) {
    for (int l = 0; l < MAX_LAYERS; l++) if (e->bind[l][in].set) return true;
    return false;
}
bool pe_dev_uses(const pe_engine *e, int slot, int kind, int n) {
    if (!e || slot < 1 || slot > PE_MAX_DEVICES || !e->dev[slot].set) return false;
    if (e->dev[slot].join) return true;
    if (kind == 0) return n >= 0 && n < PE_DEV_BUTTONS && bound_anywhere(e, dev_in(slot, n));
    if (kind == 1) { for (int h = 0; h < 4; h++) if (bound_anywhere(e, dev_in(slot, K_HAT + h))) return true; return false; }
    if (kind == 2 && n >= 0 && n < PE_DEV_AXES)
        return e->dev[slot].ax[n].mode != A_OFF || bound_anywhere(e, dev_in(slot, K_AXIS + 2 * n)) || bound_anywhere(e, dev_in(slot, K_AXIS + 2 * n + 1));
    return false;
}

// MARK: Layers' own stick and gyro settings

static void stick_mode_update(pe_engine *e, int s) {
    stick_t *k = &e->stick[s];
    if (k->mode == S_KEYS) stick_keys(e, k); else if (k->mode == S_DIRS) stick_dirs(e, s, e->last_tick);
}
static void apply_layers(pe_engine *e) {
    int st[MAX_LAYERS], ns = layer_stack(e, st);
    for (int s = 0; s < 2; s++) {
        int L = 0;
        for (int i = 0; i < ns - 1; i++) if (e->stick_has[st[i]][s]) { L = st[i]; break; }
        if (L == e->stick_layer[s]) continue;
        stick_t *k = &e->stick[s];
        double x = k->x, y = k->y;
        k->x = k->y = 0; stick_mode_update(e, s);            // let go of what the old setting holds
        stick_t n = e->stick_cfg[L][s];
        n.x = x; n.y = y; n.flicking = n.in_flick = false; n.last_angle = NAN; n.rest_x = n.rest_y = 0; n.ramp_t = 0;
        memset(n.keys_down, 0, sizeof n.keys_down);
        *k = n; e->stick_layer[s] = L;
        stick_mode_update(e, s);
    }
    int R = 0;
    for (int i = 0; i < ns - 1; i++) if (e->route_has[st[i]]) { R = st[i]; break; }
    if (R != e->route_layer) {
        // Held buttons keep their press's route (route_press); sticks, triggers and gyro follow the new table now.
        memcpy(e->route, e->route_cfg[R], sizeof e->route);
        memcpy(e->control_route, e->control_route_cfg[R], sizeof e->control_route);
        e->route_layer = R;
        update_triggers(e);
    }
    int G = 0;
    for (int i = 0; i < ns - 1; i++) if (e->gyro_has[st[i]]) { G = st[i]; break; }
    if (G != e->gyro_layer) { load_gyro(e, &e->gyro_cfg[G]); e->gyro_layer = G; e->gyro_stick_x = e->gyro_stick_y = 0; e->eu_init = false; }
    update_pad_sticks(e);
    update_triggers(e);      // a driving stick may have come or gone
}

// MARK: Macros

static void run_macro(pe_engine *e, int n, double now) {
    if (n < 0 || n >= MAX_MACROS || !e->macro_run[n]) return;
    macro_t *m = &e->macros[n];
    macro_hold_t *held = &e->macro_held[n];
    while (e->macro_pos[n] < m->n) {
        const mstep_t *st = &m->step[e->macro_pos[n]++];
        switch (st->kind) {
        case MS_DOWN:
            if (st->o.kind == O_MACRO) break;                 // no macros inside macros
            out_set(e, st->o, true);
            if (held->n < MAX_STEPS) held->o[held->n++] = st->o;
            break;
        case MS_UP:
            for (int i = 0; i < held->n; i++) if (held->o[i].kind == st->o.kind && held->o[i].code == st->o.code) {
                out_set(e, st->o, false); held->o[i] = held->o[--held->n]; break;
            }
            break;
        case MS_WAIT:
            if (e->ntimers >= MAX_TIMERS) goto complete;
            timer_add(e, now + st->ms / 1000.0, T_MACRO, n, 0); return;
        case MS_TEXT: if (st->text && e->sink.text) e->sink.text(e->sink.ctx, st->text); break;
        }
    }
complete:
    for (int i = held->n - 1; i >= 0; i--) out_set(e, held->o[i], false);
    held->n = 0;                   // nothing stays held after a macro
    e->macro_run[n] = false;
}

// MARK: Radial menus

static int menu_pick(const menu_t *mn, double x, double y) {
    if (!mn->n || mn->layout == 3) return -1;
    if (mn->layout == 1) {
        int cols = (int)ceil(sqrt(mn->n)), rows = (mn->n + cols - 1) / cols;
        int col = (int)floor((x + 1) * 0.5 * cols), row = (int)floor((1 - y) * 0.5 * rows);
        col = col < 0 ? 0 : col >= cols ? cols - 1 : col; row = row < 0 ? 0 : row >= rows ? rows - 1 : row;
        int pick = row * cols + col; return pick < mn->n ? pick : mn->n - 1;
    }
    if (mn->layout == 2) { int i = (int)floor((x + 1) * 0.5 * mn->n); return i < 0 ? 0 : i >= mn->n ? mn->n - 1 : i; }
    double angle = atan2(x, y) * 180 / M_PI; if (angle < 0) angle += 360;
    return (int)floor((angle + 180.0 / mn->n) / (360.0 / mn->n)) % mn->n;
}
bool pe_menu_absolute(pe_engine *e, double x, double y) {
    if (!e || e->menu_open < 0 || e->menus[e->menu_open].stick != 2 || !isfinite(x) || !isfinite(y)) return false;
    int sel = menu_pick(&e->menus[e->menu_open], fmax(-1,fmin(1,x*2-1)), fmax(-1,fmin(1,1-y*2)));
    if (sel != e->menu_sel) { e->menu_sel = sel; if (e->sink.menu) e->sink.menu(e->sink.ctx,e->menu_open,sel); }
    return true;
}
#define PE_MENU_REACH 80.0   /* the virtual stick's length (mouse counts) */
#define PE_MENU_PICK 30.0    /* how far it must be pushed before a slice is chosen */
bool pe_menu_mouse(pe_engine *e, double dx, double dy) {
    if (!e || e->menu_open < 0 || e->menus[e->menu_open].stick != 2) return false;
    const menu_t *mn = &e->menus[e->menu_open];
    if (!mn->n || !isfinite(dx) || !isfinite(dy) || (dx == 0 && dy == 0)) return true;
    // Movement steers a small virtual stick: noise and a hand's small wobbles no longer flick between
    // slices, and moving the other way swings it across. Nothing is chosen until it has gone far enough.
    e->menu_vx += dx; e->menu_vy += dy;
    double reach = sqrt(e->menu_vx * e->menu_vx + e->menu_vy * e->menu_vy);
    if (reach > PE_MENU_REACH) { e->menu_vx *= PE_MENU_REACH / reach; e->menu_vy *= PE_MENU_REACH / reach; reach = PE_MENU_REACH; }
    if (reach < PE_MENU_PICK) return true;
    int selected = menu_pick(mn, e->menu_vx / PE_MENU_REACH, -e->menu_vy / PE_MENU_REACH);
    if (selected != e->menu_sel) {
        e->menu_sel = selected;
        if (e->sink.menu) e->sink.menu(e->sink.ctx, e->menu_open, selected);
    }
    return true;
}

static void menu_begin(pe_engine *e, int n) {
    if (n < 0 || n >= MAX_MENUS || !e->menus[n].set || e->menu_open >= 0) return;
    e->menu_open = n; e->menu_sel = -1; e->menu_vx = e->menu_vy = 0;
    int s = e->menus[n].stick;
    if (s < 2) { stick_t *k = &e->stick[s]; k->x = k->y = 0; stick_mode_update(e, s); update_pad_sticks(e); }
    else e->m_rest_x = e->m_rest_y = 0;
    if (e->sink.menu) e->sink.menu(e->sink.ctx, n, -1);
}
static void menu_end(pe_engine *e) {
    int n = e->menu_open, sel = e->menu_sel;
    if (n < 0) return;
    e->menu_open = -1; e->menu_sel = -1;
    if (e->sink.menu) e->sink.menu(e->sink.ctx, n, -2);
    if (sel >= 0 && sel < e->menus[n].n) pulse(e, &e->menus[n].slice[sel], e->last_tick);
    // The stick goes back to what it does, where it is now.
    int s = e->menus[n].stick;
    if (s == 2) return;
    stick_t *k = &e->stick[s];
    k->x = e->raw_axis[s ? PE_AXIS_RX : PE_AXIS_LX] / 32767.0; k->y = -e->raw_axis[s ? PE_AXIS_RY : PE_AXIS_LY] / 32767.0;
    stick_mode_update(e, s); update_pad_sticks(e);
}

// MARK: Touchpad

void pe_touch(pe_engine *e, int f, bool down, float fx, float fy, double now) {
    if (!e || f < 0 || f > 1 || !pe_uses_touch(e)) return;
    pe_tick(e, now);
    bool was = e->f_down[f]; double px = e->f_x[f], py = e->f_y[f];
    double x = fmin(1, fmax(0, fx)), y = fmin(1, fmax(0, fy));
    e->f_down[f] = down;
    if (down) { e->f_x[f] = x; e->f_y[f] = y; }
    double dx = down && was ? x - px : 0, dy = down && was ? y - py : 0;
    switch (e->touch_mode) {
    case TM_MOUSE:
        if (f != 0 || (!dx && !dy)) break;
        // The pad is about twice as wide as it's tall: the same finger movement, the same pointer movement.
        if (e->f_down[1]) goto scroll;
        mouse_out(e, dx * e->touch_sens, dy * e->touch_sens * 0.5);
        break;
    case TM_SCROLL:
        if (f != 0 || !dy) break;
    scroll:
        // Finger up moves the page up (scrolls down), like a Mac trackpad: wheel −.
        e->scroll_rest += dy * e->touch_scroll;
        { int n = (int)e->scroll_rest; if (n) { e->scroll_rest -= n; if (e->sink.wheel) e->sink.wheel(e->sink.ctx, n); } }
        break;
    case TM_ZONES:
        if (f != 0) break;
        {
            int z = down ? touch_zone_of(x, y) : -1;
            if (z != e->touch_zone) {
                if (e->touch_zone >= 0) set_input(e, PE_TZ1 + e->touch_zone, false, now);
                e->touch_zone = z;
                if (z >= 0) set_input(e, PE_TZ1 + z, true, now);
            }
        }
        break;
    }
}

// MARK: Tilt

void pe_accel(pe_engine *e, float ax, float ay, float az, double now) {
    if (!e) return;
    double g = sqrt(ax * ax + ay * ay + az * az);
    if (g <= 0) return;
    // For quiet tracking of the gyro's drift: which way gravity points, lightly smoothed.
    {
        double u[3] = { ax / g, ay / g, az / g };
        for (int k = 0; k < 3; k++) e->acc_up[k] = e->acc_init ? e->acc_up[k] + (u[k] - e->acc_up[k]) * 0.1 : u[k];
        e->acc_init = true; e->acc_at = now;
    }
    if (e->gyro_out == G_WHEEL && e->control_route[4] != 1 && e->control_route[4] != 3) { pe_tick(e, now); wheel_gravity(e, ax / g, ay / g, az / g, g); }
    if (!pe_uses_tilt(e)) return;
    pe_tick(e, now);
    // Which way is up, for turning about gravity: followed slowly, so a shake of the hand doesn't tip it.
    {
        double ux = ax / g, uy = ay / g, uz = az / g;
        if (!e->up_init) { e->up[0] = ux; e->up[1] = uy; e->up[2] = uz; e->up_init = true; }
        else { e->up[0] += (ux - e->up[0]) * 0.04; e->up[1] += (uy - e->up[1]) * 0.04; e->up[2] += (uz - e->up[2]) * 0.04; }
    }
    if (!e->tilt_on || e->control_route[6] == 1 || e->control_route[6] == 3) return;
    double roll = atan2(ax, ay) * 180 / M_PI, pitch = atan2(az, ay) * 180 / M_PI;
    if (e->tilt_invx) roll = -roll;
    // Forward and back count from how you usually hold it: learned while it's held still.
    if (!e->pitch_init) { e->pitch_neutral = pitch; e->pitch_init = true; }
    else if (e->still_since && now - e->still_since > 1) e->pitch_neutral += (pitch - e->pitch_neutral) * 0.02;
    double p = pitch - e->pitch_neutral;
    if (e->tilt_invy) p = -p;
    double on = e->tilt_angle, off = e->tilt_angle * 0.7;
    bool r = e->physical[PE_TILT_RIGHT] ? roll > off : roll > on, l = e->physical[PE_TILT_LEFT] ? roll < -off : roll < -on;
    bool fw = e->physical[PE_TILT_FWD] ? p > off : p > on, bk = e->physical[PE_TILT_BACK] ? p < -off : p < -on;
    set_input(e, PE_TILT_RIGHT, r, now); set_input(e, PE_TILT_LEFT, l, now);
    set_input(e, PE_TILT_FWD, fw, now); set_input(e, PE_TILT_BACK, bk, now);
}

// Only binding lines may differ. All other settings must match byte-for-byte.
static const char *next_config_line(const char *p, size_t *length) {
    while (*p) {
        const char *end = strchr(p, '\n'); if (!end) end = p + strlen(p);
        if (strncmp(p, "bind ", 5)) { *length = (size_t)(end - p); return p; }
        p = *end ? end + 1 : end;
    }
    *length = 0; return p;
}
bool pe_update_bindings(pe_engine *e, const char *text) {
    if (!e || !text || !e->source_text) return false;
    // Re-saving equivalent runtime text must never cancel a toggle, pulse or sequence.
    if (!strcmp(e->source_text, text)) return true;
    const char *a = e->source_text, *b = text;
    while (*a || *b) {
        size_t na, nb; a = next_config_line(a, &na); b = next_config_line(b, &nb);
        if (na != nb || memcmp(a, b, na)) return false;
        if (!*a || !*b) { if (*a != *b) return false; break; }
        a += na; b += nb; if (*a) a++; if (*b) b++;
    }
    pe_engine *next = pe_create(text, (pe_sink){0});
    if (!next) return false;
    bool changed[PE_ALL_INPUTS] = {0};
    for (int i = 0; i < PE_ALL_INPUTS; i++) {
        for (int l = 0; l < MAX_LAYERS; l++)
            if (memcmp(&e->bind[l][i], &next->bind[l][i], sizeof(binding_t))) changed[i] = true;
        if (changed[i] && e->press[i].phase == P_SIM) { pe_destroy(next); return false; }
    }
    // Actions copy their output values or retain stable binding-table addresses. An
    // unrelated edit can keep them alive; only editing their owner needs replacement.
    if (e->menu_open >= 0 && (e->menu_owner < 0 || e->menu_owner >= PE_ALL_INPUTS || changed[e->menu_owner])) { pe_destroy(next); return false; }
    for (int m = 0; m < MAX_MACROS; m++) if (e->macro_run[m]) {
        int owner = e->macro_owner[m];
        if (owner < 0 || owner >= PE_ALL_INPUTS || changed[owner]) { pe_destroy(next); return false; }
    }
    for (int t = 0; t < e->ntimers; t++) {
        const timer_t_ *timer = &e->timers[t];
        if (timer->kind == T_RELEASE_OUTS) {
            int owner = e->pulse_owner[timer->a];
            if (owner < 0 || owner >= PE_ALL_INPUTS || changed[owner]) { pe_destroy(next); return false; }
        }
    }
    for (int i = 0; i < PE_ALL_INPUTS; i++) {
        const press_t *p = &e->press[i];
        if (p->phase != P_SIM && p->phase != P_SIM_PENDING) continue;
        int peer = p->b ? p->b->sim_with : -1;
        if (changed[i] || (peer >= 0 && peer < PE_ALL_INPUTS && changed[peer])) { pe_destroy(next); return false; }
    }
    for (int k = 0; k < KEYS; k++) if (e->key_toggle[k] && (e->key_toggle_owner[k] < 0 || e->key_toggle_owner[k] >= PE_ALL_INPUTS)) { pe_destroy(next); return false; }
    for (int b = 0; b < PE_MOUSE_BUTTONS; b++) if (e->mouse_toggle[b] && (e->mouse_toggle_owner[b] < 0 || e->mouse_toggle_owner[b] >= PE_ALL_INPUTS)) { pe_destroy(next); return false; }
    for (int k = 0; k < KEYS; k++) if (e->key_toggle[k] && changed[e->key_toggle_owner[k]]) {
        e->key_toggle[k] = false; e->key_toggle_owner[k] = -1; out_set(e, (out_t){ O_KEY, (short)k }, false);
    }
    for (int b = 0; b < PE_MOUSE_BUTTONS; b++) if (e->mouse_toggle[b] && changed[e->mouse_toggle_owner[b]]) {
        e->mouse_toggle[b] = false; e->mouse_toggle_owner[b] = -1; out_set(e, (out_t){ O_MOUSE, (short)b }, false);
    }
    clear_controller_toggles(e, changed);
    // Captured bindings stay at the same address after the table copy.
    for (int i = 0; i < PE_ALL_INPUTS; i++) {
        if (!changed[i]) continue;
        timers_cancel(e, T_TURBO, i);
        timers_cancel(e, T_HOLD, i);
        timers_cancel(e, T_DOUBLE_WAIT, i);
        press_t *p = &e->press[i];
        if (p->passthrough) {
            int t = pass_target(e, i); if (t >= 0) out_set(e, (out_t){ O_PAD, (short)t }, false);
        } else if (!p->turbo_off) outs_set(e, &p->active, false);
        memset(p, 0, sizeof *p);
        // Keep physical state until release; a changed hold cannot spuriously press its replacement.
    }
    memcpy(e->bind, next->bind, sizeof e->bind);
    // Persistent mode actions outlive the physical press, so their captured active
    // outputs above cannot release them. Clear only a replaced binding's latch.
    for (int l = 1; l < MAX_LAYERS; l++) {
        int owner = e->layer_toggle_owner[l];
        if (e->layer_toggled[l] && owner >= 0 && owner < PE_ALL_INPUTS && changed[owner]) {
            e->layer_toggled[l] = false; e->layer_toggle_owner[l] = -1;
        }
    }
    int gyro_owner = e->gyro_toggle_owner;
    if (e->gyro_toggled && gyro_owner >= 0 && gyro_owner < PE_ALL_INPUTS && changed[gyro_owner]) {
        e->gyro_toggled = false; e->gyro_toggle_owner = -1;
    }
    apply_layers(e); report_state(e);
    free(e->source_text); e->source_text = next->source_text; next->source_text = NULL;
    pe_destroy(next);
    return true;
}

bool pe_calibration_is_manual(const pe_engine *e) { return e && e->cal_manual; }
bool pe_calibration_get(const pe_engine *e, double bias[3]) {
    if (!e || !e->cal_have) return false;
    bias[0] = e->cal_x; bias[1] = e->cal_y; bias[2] = e->cal_z;
    return true;
}
void pe_calibration_set(pe_engine *e, const double bias[3]) {
    if (!e || !isfinite(bias[0]) || !isfinite(bias[1]) || !isfinite(bias[2])) return;
    e->cal_x = bias[0]; e->cal_y = bias[1]; e->cal_z = bias[2]; e->cal_have = true; e->cal_done = true; e->q_pending_set = false;
}

bool pe_motion_paused(const pe_engine *e) { return e && e->gyro_off_holds > 0; }

int pe_active_layer(const pe_engine *e) { return e ? top_layer(e) : 0; }
/// The steering wheel: how far it's turned (degrees, right +, inverted when set), its full lock and the straight
/// range. Returns false when the gyro isn't a wheel.
bool pe_wheel_state(const pe_engine *e, double *angle, double *lock, double *dead) {
    if (!e || e->gyro_out != G_WHEEL) return false;
    double a = e->wh_init ? pe_wheel_angle(e->wh_up) : 0;
    if (e->g_invx) a = -a;
    if (angle) *angle = a;
    if (lock) *lock = e->g_wheel;
    if (dead) *dead = e->g_wheeldead;
    return true;
}
bool pe_input_held(const pe_engine *e, int input) { return e && input >= 0 && input < PE_ALL_INPUTS && e->physical[input]; }
/// Inputs whose press switched something on that's still on (a toggled key, button, layer or the gyro).
int pe_toggled_inputs(const pe_engine *e, int *out, int max) {
    if (!e || !out || max <= 0) return 0;
    int n = 0;
    #define ADD(owner) do { int o_ = (owner); if (o_ >= 0 && o_ < PE_ALL_INPUTS && n < max) { bool seen_ = false; for (int j_ = 0; j_ < n; j_++) if (out[j_] == o_) seen_ = true; if (!seen_) out[n++] = o_; } } while (0)
    for (int k = 0; k < KEYS; k++) if (e->key_toggle[k]) ADD(e->key_toggle_owner[k]);
    for (int b = 0; b < PE_MOUSE_BUTTONS; b++) if (e->mouse_toggle[b]) ADD(e->mouse_toggle_owner[b]);
    for (int b = 0; b < PE_PAD_BUTTONS; b++) if (e->pad_toggle[b]) ADD(e->pad_toggle_owner[b]);
    for (int t = 0; t < 2; t++) if (e->trig_toggle[t]) ADD(e->trig_toggle_owner[t]);
    for (int l = 1; l < MAX_LAYERS; l++) if (e->layer_toggled[l]) ADD(e->layer_toggle_owner[l]);
    if (e->gyro_toggled) ADD(e->gyro_toggle_owner);
    #undef ADD
    return n;
}
int pe_active_gyro(const pe_engine *e) { return !e || !e->gyro_out ? -1 : gyro_enabled(e) ? 1 : 0; }

// Tuning-only swaps retain every runtime owner; structural output changes still rebuild.
static const char *next_tuning_line(const char *p, size_t *length) {
    while (*p) {
        const char *end = strchr(p, '\n'); if (!end) end = p + strlen(p);
        if (strncmp(p, "stick ", 6) && strncmp(p, "gyro ", 5)) {
            *length = (size_t)(end - p); return p;
        }
        p = *end ? end + 1 : end;
    }
    *length = 0; return p;
}
static bool same_gyro_config(const gyro_cfg_t *a, const gyro_cfg_t *b) {
    return a->out == b->out && a->yaw == b->yaw && a->def == b->def &&
        a->invx == b->invx && a->invy == b->invy && a->autocal == b->autocal && a->euro == b->euro &&
        a->min == b->min && a->max == b->max && a->lo == b->lo && a->hi == b->hi &&
        a->smooth == b->smooth && a->tight == b->tight && a->stickfull == b->stickfull &&
        a->stickmin == b->stickmin && a->stickpow == b->stickpow && a->xs == b->xs && a->ys == b->ys && a->yw == b->yw &&
        a->rw == b->rw && a->mincut == b->mincut && a->beta == b->beta;
}
static bool update_tuning(pe_engine *e, const char *text) {
    const char *a = e->source_text, *b = text;
    while (*a || *b) {
        size_t na, nb; a = next_tuning_line(a, &na); b = next_tuning_line(b, &nb);
        if (na != nb || memcmp(a, b, na)) return false;
        if (!*a || !*b) { if (*a != *b) return false; break; }
        a += na; b += nb; if (*a) a++; if (*b) b++;
    }
    pe_engine *next = pe_create(text, (pe_sink){0});
    if (!next) return false;
    bool compatible = true;
    for (int l = 0; l < MAX_LAYERS; l++) {
        for (int s = 0; s < 2; s++) {
            const stick_t *old = &e->stick_cfg[l][s], *n = &next->stick_cfg[l][s];
            bool old_simple = old->mode == S_PAD || old->mode == S_MOUSE || old->mode == S_SCROLL || old->mode == S_NONE || old->mode == S_KEYS || old->mode == S_DRIVE;
            bool new_simple = n->mode == S_PAD || n->mode == S_MOUSE || n->mode == S_SCROLL || n->mode == S_NONE || n->mode == S_KEYS || n->mode == S_DRIVE;
            bool structure_changed = old->mode != n->mode || old->to != n->to || memcmp(old->keys, n->keys, sizeof old->keys);
            if (e->stick_has[l][s] != next->stick_has[l][s] ||
                (structure_changed && !(old_simple && new_simple)) || old->mode == S_FLICK) compatible = false;
        }
        const gyro_cfg_t *old = &e->gyro_cfg[l], *n = &next->gyro_cfg[l];
        if (e->gyro_has[l] != next->gyro_has[l] || old->def != n->def || old->autocal != n->autocal) compatible = false;
    }
    if (!compatible) { pe_destroy(next); return false; }
    bool gyro_changed = !same_gyro_config(&e->gyro_cfg[e->gyro_layer], &next->gyro_cfg[e->gyro_layer]);
    bool gyro_output_changed = e->gyro_cfg[e->gyro_layer].out != next->gyro_cfg[e->gyro_layer].out;
    bool gyro_was_off = e->gyro_out == G_OFF;
    memcpy(e->stick_cfg, next->stick_cfg, sizeof e->stick_cfg);
    memcpy(e->gyro_cfg, next->gyro_cfg, sizeof e->gyro_cfg);
    e->uses_gyro = next->uses_gyro; e->world_on = next->world_on;
    // The configuration ends before x; the input position, holds and integrators follow it.
    for (int s = 0; s < 2; s++) {
        stick_t *old = &e->stick[s];
        const stick_t *config = &e->stick_cfg[e->stick_layer[s]][s];
        if (old->mode == S_KEYS && (old->mode != config->mode || memcmp(old->keys, config->keys, sizeof old->keys))) {
            // Release with the old key codes before installing their replacement.
            double x = old->x, y = old->y;
            old->x = old->y = 0; stick_keys(e, old); old->x = x; old->y = y;
        }
        memcpy(old, config, offsetof(stick_t, x));
        stick_mode_update(e, s);
    }
    if (gyro_changed) {
        load_gyro(e, &e->gyro_cfg[e->gyro_layer]);
        if (gyro_output_changed) { e->gyro_stick_x = e->gyro_stick_y = 0; if (gyro_was_off) e->last_gyro = 0; }
        memset(e->smooth_buf, 0, sizeof e->smooth_buf); e->smooth_i = 0; e->eu_init = false;
    }
    update_pad_sticks(e);
    update_triggers(e);
    free(e->source_text); e->source_text = next->source_text; next->source_text = NULL;
    pe_destroy(next);
    return true;
}
bool pe_update_profile(pe_engine *e, const char *text) {
    if (!e || !text || !e->source_text) return false;
    return pe_update_bindings(e, text) || update_tuning(e, text);
}

static void release_input_range(pe_engine *e, int first, int end) {
    bool affected[PE_ALL_INPUTS] = {0};
    for (int i = first; i < end; i++) affected[i] = true;
    for (int i = 0; i < PE_ALL_INPUTS; i++) if (e->press[i].phase == P_SIM && e->press[i].b) {
        int peer = e->press[i].b->sim_with;
        if (peer >= 0 && peer < PE_ALL_INPUTS && (affected[i] || affected[peer])) affected[i] = affected[peer] = true;
    }
    if (e->menu_open >= 0 && e->menu_owner >= 0 && e->menu_owner < PE_ALL_INPUTS && affected[e->menu_owner]) close_menu_without_action(e);
    for (int i = 0; i < PE_ALL_INPUTS; i++) if (affected[i]) {
        timers_cancel(e, T_HOLD, i); timers_cancel(e, T_TURBO, i);
        timers_cancel(e, T_DOUBLE_WAIT, i); timers_cancel(e, T_SIM_WAIT, i);
        press_t *p = &e->press[i];
        if (p->passthrough) { int out = pass_target(e, i); if (out >= 0) out_set(e, (out_t){ O_PAD, (short)out }, false); }
        else if (!p->turbo_off) outs_set(e, &p->active, false);
        memset(p, 0, sizeof *p); e->physical[i] = false;
    }
    for (int t = 0; t < e->ntimers; t++) if (e->timers[t].kind == T_RELEASE_OUTS) {
        int pulse = e->timers[t].a, owner = e->pulse_owner[pulse];
        if (owner >= 0 && owner < PE_ALL_INPUTS && affected[owner]) {
            outs_set(e, &e->pulse_store[pulse], false);
            e->timers[t] = e->timers[--e->ntimers]; t--;
        }
    }
    for (int m = 0; m < MAX_MACROS; m++) {
        int owner = e->macro_owner[m];
        if (e->macro_run[m] && owner >= 0 && owner < PE_ALL_INPUTS && affected[owner]) {
            timers_cancel(e, T_MACRO, m);
            for (int i = e->macro_held[m].n - 1; i >= 0; i--) out_set(e, e->macro_held[m].o[i], false);
            e->macro_held[m].n = 0; e->macro_run[m] = false;
        }
    }
    for (int k = 0; k < KEYS; k++) {
        int owner = e->key_toggle_owner[k];
        if (e->key_toggle[k] && owner >= 0 && owner < PE_ALL_INPUTS && affected[owner]) {
            e->key_toggle[k] = false; e->key_toggle_owner[k] = -1; out_set(e, (out_t){ O_KEY, (short)k }, false);
        }
    }
    for (int b = 0; b < PE_MOUSE_BUTTONS; b++) {
        int owner = e->mouse_toggle_owner[b];
        if (e->mouse_toggle[b] && owner >= 0 && owner < PE_ALL_INPUTS && affected[owner]) {
            e->mouse_toggle[b] = false; e->mouse_toggle_owner[b] = -1; out_set(e, (out_t){ O_MOUSE, (short)b }, false);
        }
    }
    clear_controller_toggles(e, affected);
    // Toggled layers and the gyro toggle stay as they are: they are modes, not held outputs, so nothing
    // sticks if they outlive the input. A Steam Controller report gap or a reconnect used to drop the
    // user back to the base layer.
    if (e->menu_open >= 0 && e->menu_owner >= 0 && e->menu_owner < PE_ALL_INPUTS && affected[e->menu_owner]) {
        int menu = e->menu_open; e->menu_open = e->menu_sel = -1;
        if (e->sink.menu) e->sink.menu(e->sink.ctx, menu, -2);
    }
    for (int i = 0; i < e->nhist; i++) if (affected[e->hist_in[i]]) { e->nhist = 0; break; }
    apply_layers(e); update_triggers(e); report_state(e);
}
void pe_release_device(pe_engine *e, int slot, double now) {
    if (!e || slot < 1 || slot > PE_MAX_DEVICES) return;
    (void)now; // Never run pending actions while removing their source.
    e->dev[slot].hat = 0;
    for (int a = 0; a < PE_DEV_AXES; a++) { e->dev[slot].ax[a].v = 0; e->dev[slot].ax[a].pos = e->dev[slot].ax[a].neg = false; }
    int first = PE_INPUTS + (slot - 1) * PE_DEV_INPUTS;
    release_input_range(e, first, first + PE_DEV_INPUTS);
}
void pe_release_main(pe_engine *e, double now) {
    if (!e) return;
    e->gyro_touched = false;
    (void)now;
    for (int b = 0; b < PE_PAD_BUTTONS; b++) if (e->route_down[b]) {
        if (e->route_press[b] == 1 || e->route_press[b] == 2) out_set(e, (out_t){ O_PAD, (short)b }, false);
        e->route_down[b] = false;
    }
    for (int s = 0; s < 2; s++) {
        e->stick[s].x = e->stick[s].y = 0;
        if (e->stick[s].mode == S_KEYS) stick_keys(e, &e->stick[s]);
        e->stick[s].flicking = e->stick[s].in_flick = false;
        e->stick[s].rest_x = e->stick[s].rest_y = e->stick[s].ramp_t = 0;
    }
    memset(e->raw_axis, 0, sizeof e->raw_axis);
    memset(e->trig_started,0,sizeof e->trig_started); memset(e->trig_fast,0,sizeof e->trig_fast);
    memset(e->trig_hair,0,sizeof e->trig_hair); memset(e->trig_hair_seen,0,sizeof e->trig_hair_seen);
    memset(e->menu_consumed,0,sizeof e->menu_consumed);
    e->gyro_stick_x = e->gyro_stick_y = 0; e->last_gyro = 0;
    e->cal_mode = 0; e->still_since = 0; e->eu_init = false; e->q_start = 0; e->acc_init = false;
    memset(e->smooth_buf, 0, sizeof e->smooth_buf); e->smooth_i = 0;
    e->f_down[0] = e->f_down[1] = false; e->touch_zone = e->touch_click_in = -1;
    e->pitch_init = false;
    release_input_range(e, 0, PE_INPUTS);
}

bool pe_touch_passthrough(const pe_engine *e) { return !e || e->control_route[5] == 0 || e->control_route[5] == 1 || e->control_route[5] == 2; }

void pe_gyro_reading(const pe_engine *e, double *speed, double *sens, double *out) {
    if (speed) *speed = e ? e->g_last_speed : 0;
    if (sens) *sens = e ? e->g_last_sens : 0;
    if (out) *out = e ? e->g_last_out : 0;
}
