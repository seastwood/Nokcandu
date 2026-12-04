// Nokcandu Streams: the wrapper Swift uses for PlayStation Remote Play. Everything Chiaki-specific stays here.
// SPDX-License-Identifier: GPL-3.0-only
#include "nk_ps_internal.h"

#include <chiaki/common.h>
#include <chiaki/controller.h>
#include <chiaki/discovery.h>
#include <chiaki/discoveryservice.h>
#include <chiaki/ecdh.h>
#include <chiaki/log.h>
#include <chiaki/opusencoder.h>
#include <chiaki/orientation.h>
#include <chiaki/time.h>
#include <chiaki/regist.h>
#include <chiaki/session.h>
#include <chiaki/thread.h>

#include <curl/curl.h>

#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

// MARK: Logging

static void nk_log_forward(ChiakiLogLevel level, const char *msg, void *user) {
    nk_log_target *t = user;
    if (t && t->fn && msg) t->fn(t->ctx, (int)level, msg);
}

void nk_log_setup(ChiakiLog *log, nk_log_target *target, nk_ps_log_fn fn, void *ctx) {
    target->fn = fn; target->ctx = ctx;
    // Errors, warnings and information; verbose and debug only flood the stream log.
    chiaki_log_init(log, CHIAKI_LOG_ERROR | CHIAKI_LOG_WARNING | CHIAKI_LOG_INFO, nk_log_forward, target);
}

void nk_copy(char *dst, size_t size, const char *src) {
    if (!size) return;
    if (!src) { dst[0] = 0; return; }
    strncpy(dst, src, size - 1);
    dst[size - 1] = 0;
}

static pthread_once_t nk_init_once = PTHREAD_ONCE_INIT;
static int nk_init_result = -1;
static void nk_init_run(void) {
    // curl once, before any thread uses it (internet sessions), then Chiaki.
    if (curl_global_init(CURL_GLOBAL_DEFAULT) != CURLE_OK) { nk_init_result = -1; return; }
    nk_init_result = chiaki_lib_init() == CHIAKI_ERR_SUCCESS ? 0 : -1;
}
int nk_ps_init(void) { pthread_once(&nk_init_once, nk_init_run); return nk_init_result; }

const char *nk_ps_library_version(void) { return "chiaki-ng 43728af (2026-11-03, after v1.10.1)"; }

int nk_ps_target(bool ps5, const char *system_version) {
    ChiakiDiscoveryHost host;
    memset(&host, 0, sizeof host);
    host.system_version = system_version ? system_version : "";
    host.host_type = ps5 ? "PS5" : "PS4";
    host.device_discovery_protocol_version = ps5 ? CHIAKI_DISCOVERY_PROTOCOL_VERSION_PS5 : CHIAKI_DISCOVERY_PROTOCOL_VERSION_PS4;
    ChiakiTarget t = chiaki_discovery_host_system_version_target(&host);
    if (ps5 && !chiaki_target_is_ps5(t)) t = CHIAKI_TARGET_PS5_1;
    if (!ps5 && (chiaki_target_is_ps5(t) || t == CHIAKI_TARGET_PS4_UNKNOWN)) t = CHIAKI_TARGET_PS4_10;
    return (int)t;
}

// MARK: Discovery

struct nk_ps_discovery {
    ChiakiDiscoveryService service;
    ChiakiLog log;
    nk_log_target log_target;
    nk_ps_discovery_fn fn;
    void *ctx;
};

static void nk_discovery_hosts(ChiakiDiscoveryHost *hosts, size_t count, void *user) {
    nk_ps_discovery *d = user;
    if (!d || !d->fn) return;
    nk_ps_console list[16];
    int n = 0;
    for (size_t i = 0; i < count && n < 16; i++) {
        ChiakiDiscoveryHost *h = &hosts[i];
        if (!h->host_addr) continue;
        nk_ps_console *c = &list[n++];
        memset(c, 0, sizeof *c);
        c->state = h->state == CHIAKI_DISCOVERY_HOST_STATE_READY ? 1 : h->state == CHIAKI_DISCOVERY_HOST_STATE_STANDBY ? 2 : 0;
        c->ps5 = chiaki_discovery_host_is_ps5(h);
        c->request_port = h->host_request_port;
        nk_copy(c->address, sizeof c->address, h->host_addr);
        nk_copy(c->name, sizeof c->name, h->host_name);
        nk_copy(c->id, sizeof c->id, h->host_id);
        nk_copy(c->type, sizeof c->type, h->host_type);
        nk_copy(c->system_version, sizeof c->system_version, h->system_version);
        nk_copy(c->protocol_version, sizeof c->protocol_version, h->device_discovery_protocol_version);
        nk_copy(c->running_app, sizeof c->running_app, h->running_app_name);
        nk_copy(c->running_title_id, sizeof c->running_title_id, h->running_app_titleid);
    }
    d->fn(d->ctx, list, n);
}

nk_ps_discovery *nk_ps_discovery_start(const char *address, nk_ps_discovery_fn fn, nk_ps_log_fn logfn, void *ctx) {
    if (nk_ps_init() != 0) return NULL;
    nk_ps_discovery *d = calloc(1, sizeof *d);
    if (!d) return NULL;
    d->fn = fn; d->ctx = ctx;
    nk_log_setup(&d->log, &d->log_target, logfn, ctx);

    ChiakiDiscoveryServiceOptions o;
    memset(&o, 0, sizeof o);
    o.ping_ms = 500;
    o.ping_initial_ms = 500;
    o.host_drop_pings = 3;
    o.cb = nk_discovery_hosts;
    o.cb_user = d;
    struct sockaddr_storage send;
    memset(&send, 0, sizeof send);
    struct sockaddr_storage broadcasts[16];
    size_t nb = 0;
    if (address && address[0]) {
        // One console at a known address.
        o.hosts_max = 1;
        o.send_host = (char *)address;
        if (strchr(address, ':')) { send.ss_family = AF_INET6; o.send_addr_size = sizeof(struct sockaddr_in6); }
        else { send.ss_family = AF_INET; o.send_addr_size = sizeof(struct sockaddr_in); }
        o.send_addr = &send;
    } else {
        // Every local IPv4 network's broadcast address (as chiaki-ng does), besides 255.255.255.255.
        o.hosts_max = 16;
        struct sockaddr_in *all = (struct sockaddr_in *)&send;
        all->sin_family = AF_INET;
        all->sin_addr.s_addr = 0xffffffff;
        o.send_addr = &send;
        o.send_addr_size = sizeof(struct sockaddr_in);
        struct ifaddrs *ifs = NULL;
        if (getifaddrs(&ifs) == 0) {
            for (struct ifaddrs *i = ifs; i && nb < 16; i = i->ifa_next) {
                if (!i->ifa_addr || !i->ifa_broadaddr || i->ifa_addr->sa_family != AF_INET) continue;
                if ((i->ifa_flags & (IFF_UP | IFF_RUNNING | IFF_LOOPBACK | IFF_BROADCAST)) != (IFF_UP | IFF_RUNNING | IFF_BROADCAST)) continue;
                struct sockaddr_in *b = (struct sockaddr_in *)i->ifa_broadaddr;
                bool seen = false;
                for (size_t k = 0; k < nb; k++)
                    if (((struct sockaddr_in *)&broadcasts[k])->sin_addr.s_addr == b->sin_addr.s_addr) seen = true;
                if (seen) continue;
                memset(&broadcasts[nb], 0, sizeof broadcasts[nb]);
                memcpy(&broadcasts[nb], b, sizeof *b);
                ((struct sockaddr_in *)&broadcasts[nb])->sin_family = AF_INET;
                nb++;
            }
            freeifaddrs(ifs);
        }
        o.broadcast_addrs = nb ? broadcasts : NULL;
        o.broadcast_num = nb;
    }
    if (chiaki_discovery_service_init(&d->service, &o, &d->log) != CHIAKI_ERR_SUCCESS) { free(d); return NULL; }
    return d;
}

void nk_ps_discovery_stop(nk_ps_discovery *d) {
    if (!d) return;
    chiaki_discovery_service_fini(&d->service);
    free(d);
}

int nk_ps_wake(const char *address, const uint8_t regist_key[16], bool ps5, nk_ps_log_fn logfn, void *ctx) {
    if (nk_ps_init() != 0 || !address || !regist_key) return -1;
    ChiakiLog log;
    nk_log_target target;
    nk_log_setup(&log, &target, logfn, ctx);
    // The registration key is the credential, written as hexadecimal text (padded with zero bytes).
    char text[17];
    memcpy(text, regist_key, 16);
    text[16] = 0;
    char *end = NULL;
    unsigned long long credential = strtoull(text, &end, 16);
    if (end == text) return -1;
    return chiaki_discovery_wakeup(&log, NULL, address, (uint64_t)credential, ps5) == CHIAKI_ERR_SUCCESS ? 0 : -1;
}

// MARK: Registration

struct nk_ps_regist {
    ChiakiRegist regist;
    ChiakiLog log;
    nk_log_target log_target;
    nk_ps_regist_fn fn;
    void *ctx;
    char *address;
    bool started;
};

static void nk_regist_done(ChiakiRegistEvent *e, void *user) {
    nk_ps_regist *r = user;
    if (!r || !r->fn || !e) return;
    if (e->type != CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS || !e->registered_host) {
        r->fn(r->ctx, e->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_CANCELED ? 2 : 1, NULL);
        return;
    }
    ChiakiRegisteredHost *h = e->registered_host;
    nk_ps_registered out;
    memset(&out, 0, sizeof out);
    out.target = (int)h->target;
    out.ps5 = chiaki_target_is_ps5(h->target);
    memcpy(out.nickname, h->server_nickname, sizeof h->server_nickname); out.nickname[32] = 0;
    memcpy(out.mac, h->server_mac, 6);
    memcpy(out.regist_key, h->rp_regist_key, 16);
    memcpy(out.rp_key, h->rp_key, 16);
    out.rp_key_type = h->rp_key_type;
    out.console_pin = h->console_pin;
    memcpy(out.ap_ssid, h->ap_ssid, sizeof h->ap_ssid);
    memcpy(out.ap_bssid, h->ap_bssid, sizeof h->ap_bssid);
    memcpy(out.ap_key, h->ap_key, sizeof h->ap_key);
    memcpy(out.ap_name, h->ap_name, sizeof h->ap_name);
    r->fn(r->ctx, 0, &out);
}

nk_ps_regist *nk_ps_regist_start(const char *address, bool broadcast, int target, const uint8_t account_id[8],
                                 uint32_t pin, uint32_t console_pin, nk_ps_regist_fn fn, nk_ps_log_fn logfn, void *ctx) {
    if (nk_ps_init() != 0 || !address || !account_id) return NULL;
    nk_ps_regist *r = calloc(1, sizeof *r);
    if (!r) return NULL;
    r->fn = fn; r->ctx = ctx;
    r->address = strdup(address);
    nk_log_setup(&r->log, &r->log_target, logfn, ctx);
    ChiakiRegistInfo info;
    memset(&info, 0, sizeof info);
    info.target = (ChiakiTarget)target;
    info.host = r->address;
    info.broadcast = broadcast;
    info.psn_online_id = NULL;
    memcpy(info.psn_account_id, account_id, CHIAKI_PSN_ACCOUNT_ID_SIZE);
    info.pin = pin;
    info.console_pin = console_pin;
    info.holepunch_info = NULL;
    info.rudp = NULL;
    if (chiaki_regist_start(&r->regist, &r->log, &info, nk_regist_done, r) != CHIAKI_ERR_SUCCESS) {
        free(r->address); free(r);
        return NULL;
    }
    r->started = true;
    return r;
}

void nk_ps_regist_free(nk_ps_regist *r) {
    if (!r) return;
    if (r->started) { chiaki_regist_stop(&r->regist); chiaki_regist_fini(&r->regist); }
    free(r->address);
    free(r);
}

// MARK: Sessions

struct nk_ps_session {
    ChiakiSession session;
    ChiakiLog log;
    nk_log_target log_target;
    nk_ps_callbacks cb;
    char *address;
    ChiakiOpusEncoder encoder;
    pthread_mutex_t mic_lock;
    bool mic_connected, mic_muted, encoder_ready;
    bool started, stopped;
    pthread_mutex_t motion_lock;
    ChiakiOrientationTracker orientation;
    ChiakiAccelNewZero accel_zero;
    /// Over the internet: the PSN connection (its log is the hole punching's until the session is freed).
    nk_ps_psn *psn;
};

static void nk_event_send(nk_ps_session *s, nk_ps_event *e) { if (s->cb.event) s->cb.event(s->cb.ctx, e); }

static void nk_session_event(ChiakiEvent *ev, void *user) {
    nk_ps_session *s = user;
    if (!s || !ev) return;
    nk_ps_event e;
    memset(&e, 0, sizeof e);
    switch (ev->type) {
    case CHIAKI_EVENT_CONNECTED: e.type = NK_PS_EVENT_CONNECTED; break;
    case CHIAKI_EVENT_LOGIN_PIN_REQUEST: e.type = NK_PS_EVENT_LOGIN_PIN_REQUEST; e.pin_incorrect = ev->login_pin_request.pin_incorrect; break;
    case CHIAKI_EVENT_NICKNAME_RECEIVED:
        e.type = NK_PS_EVENT_NICKNAME;
        memcpy(e.text, ev->server_nickname, sizeof ev->server_nickname);
        e.text[sizeof ev->server_nickname < sizeof e.text ? sizeof ev->server_nickname : sizeof e.text - 1] = 0;
        break;
    case CHIAKI_EVENT_KEYBOARD_OPEN: e.type = NK_PS_EVENT_KEYBOARD_OPEN; nk_copy(e.text, sizeof e.text, ev->keyboard.text_str); break;
    case CHIAKI_EVENT_KEYBOARD_TEXT_CHANGE: e.type = NK_PS_EVENT_KEYBOARD_TEXT; nk_copy(e.text, sizeof e.text, ev->keyboard.text_str); break;
    case CHIAKI_EVENT_KEYBOARD_REMOTE_CLOSE: e.type = NK_PS_EVENT_KEYBOARD_CLOSE; break;
    case CHIAKI_EVENT_RUMBLE: e.type = NK_PS_EVENT_RUMBLE; e.left = ev->rumble.left; e.right = ev->rumble.right; break;
    case CHIAKI_EVENT_QUIT:
        e.type = NK_PS_EVENT_QUIT;
        e.quit_error = chiaki_quit_reason_is_error(ev->quit.reason);
        if (ev->quit.reason_str && ev->quit.reason_str[0])
            snprintf(e.text, sizeof e.text, "%s (%s)", chiaki_quit_reason_string(ev->quit.reason), ev->quit.reason_str);
        else nk_copy(e.text, sizeof e.text, chiaki_quit_reason_string(ev->quit.reason));
        break;
    case CHIAKI_EVENT_TRIGGER_EFFECTS:
        e.type = NK_PS_EVENT_TRIGGER_EFFECTS;
        e.trigger_type_left = ev->trigger_effects.type_left;
        e.trigger_type_right = ev->trigger_effects.type_right;
        memcpy(e.trigger_left, ev->trigger_effects.left, 10);
        memcpy(e.trigger_right, ev->trigger_effects.right, 10);
        break;
    case CHIAKI_EVENT_MOTION_RESET: e.type = NK_PS_EVENT_MOTION_RESET; nk_ps_reset_motion(s); break;
    case CHIAKI_EVENT_LED_COLOR: e.type = NK_PS_EVENT_LIGHT; e.r = ev->led_state[0]; e.g = ev->led_state[1]; e.b = ev->led_state[2]; break;
    case CHIAKI_EVENT_PLAYER_INDEX: e.type = NK_PS_EVENT_PLAYER_INDEX; e.player_index = ev->player_index; break;
    case CHIAKI_EVENT_HAPTIC_INTENSITY: e.type = NK_PS_EVENT_HAPTIC_INTENSITY; e.intensity = (int)ev->intensity; break;
    case CHIAKI_EVENT_TRIGGER_INTENSITY: e.type = NK_PS_EVENT_TRIGGER_INTENSITY; e.intensity = (int)ev->intensity; break;
    case CHIAKI_EVENT_VIDEO_FEC_FAILURE: e.type = NK_PS_EVENT_FEC_FAILURE; e.fec_frame = ev->video_fec_failure.frame_index; break;
    case CHIAKI_EVENT_HOLEPUNCH: e.type = NK_PS_EVENT_HOLEPUNCH; e.finished = ev->data_holepunch.finished; break;
    default: return;     // PSN registration (each internet session's own) needs nothing from Nokcandu
    }
    nk_event_send(s, &e);
}

static bool nk_session_video(uint8_t *buf, size_t size, int32_t lost, bool recovered, void *user) {
    nk_ps_session *s = user;
    if (!s || !s->cb.video) return true;
    return s->cb.video(s->cb.ctx, buf, size, lost, recovered);
}

static void nk_session_audio_header(ChiakiAudioHeader *h, void *user) {
    nk_ps_session *s = user;
    if (s && s->cb.audio_format && h) s->cb.audio_format(s->cb.ctx, h->channels, (int)h->rate, (int)h->frame_size);
}

static void nk_session_audio(uint8_t *buf, size_t size, void *user) {
    nk_ps_session *s = user;
    if (s && s->cb.audio && buf && size) s->cb.audio(s->cb.ctx, buf, size);
}

static void nk_session_haptics(uint8_t *buf, size_t size, void *user) {
    nk_ps_session *s = user;
    // 16-bit stereo: four bytes a frame.
    if (!s || !s->cb.haptics || !buf || size < 4 || size % 4) return;
    s->cb.haptics(s->cb.ctx, (const int16_t *)buf, size / 4);
}

static void nk_session_cant_display(void *user, bool cant) {
    nk_ps_session *s = user;
    if (!s) return;
    nk_ps_event e;
    memset(&e, 0, sizeof e);
    e.type = NK_PS_EVENT_CANT_DISPLAY;
    e.cant_display = cant;
    nk_event_send(s, &e);
}

nk_ps_session *nk_ps_session_start(const nk_ps_connect *c, const nk_ps_callbacks *cb, char *error, size_t error_size) {
    if (error && error_size) error[0] = 0;
    // An internet connection is the session's from here on, whatever happens.
    nk_ps_psn *psn = c ? c->psn : NULL;
    if (!c || !cb || (!c->address && !psn)) { if (error) nk_copy(error, error_size, "Missing connection details."); nk_ps_psn_free(psn); return NULL; }
    if (nk_ps_init() != 0) { if (error) nk_copy(error, error_size, "The Remote Play library couldn't start."); nk_ps_psn_free(psn); return NULL; }
    nk_ps_session *s = calloc(1, sizeof *s);
    if (!s) { if (error) nk_copy(error, error_size, "Out of memory."); nk_ps_psn_free(psn); return NULL; }
    s->cb = *cb;
    s->address = strdup(c->address ? c->address : "");
    s->psn = psn;
    pthread_mutex_init(&s->mic_lock, NULL);
    pthread_mutex_init(&s->motion_lock, NULL);
    chiaki_orientation_tracker_init(&s->orientation);
    chiaki_accel_new_zero_set_inactive(&s->accel_zero, true);
    s->mic_muted = true;
    nk_log_setup(&s->log, &s->log_target, cb->log, cb->ctx);

    ChiakiConnectInfo ci;
    memset(&ci, 0, sizeof ci);
    ci.ps5 = c->ps5;
    ci.host = s->address;
    memcpy(ci.regist_key, c->regist_key, sizeof ci.regist_key);
    memcpy(ci.morning, c->rp_key, sizeof ci.morning);
    ci.video_profile.width = c->width;
    ci.video_profile.height = c->height;
    ci.video_profile.max_fps = c->fps;
    ci.video_profile.bitrate = c->bitrate;
    // PS4s send H.264 only.
    ci.video_profile.codec = c->ps5 ? (ChiakiCodec)c->codec : CHIAKI_CODEC_H264;
    ci.video_profile_auto_downgrade = c->auto_downgrade;
    ci.enable_keyboard = c->keyboard;
    ci.enable_dualsense = c->dualsense;
    ci.audio_video_disabled = 0;
    ci.auto_regist = false;
    // Over the internet: Chiaki's session takes the hole-punching session (and ends it, also if init fails).
    ci.holepunch_session = psn ? nk_ps_psn_take(psn) : NULL;
    if (psn && !ci.holepunch_session) {
        if (error) nk_copy(error, error_size, "The connection through PlayStation Network isn't open.");
        pthread_mutex_destroy(&s->mic_lock);
        pthread_mutex_destroy(&s->motion_lock);
        nk_ps_psn_free(psn);
        free(s->address); free(s);
        return NULL;
    }
    ci.rudp_sock = NULL;
    memcpy(ci.psn_account_id, c->account_id, CHIAKI_PSN_ACCOUNT_ID_SIZE);
    ci.packet_loss_max = c->packet_loss_max > 0 && c->packet_loss_max < 1 ? c->packet_loss_max : 0.05;
    ci.enable_idr_on_fec_failure = c->idr_on_fec_failure;

    ChiakiErrorCode err = chiaki_session_init(&s->session, &ci, &s->log);
    if (err != CHIAKI_ERR_SUCCESS) {
        if (error) snprintf(error, error_size, "Couldn't prepare the session: %s.", chiaki_error_string(err));
        pthread_mutex_destroy(&s->mic_lock);
        pthread_mutex_destroy(&s->motion_lock);
        nk_ps_psn_release(s->psn);
        free(s->address); free(s);
        return NULL;
    }
    chiaki_session_set_event_cb(&s->session, nk_session_event, s);
    chiaki_session_set_video_sample_cb(&s->session, nk_session_video, s);
    ChiakiAudioSink audio = { .user = s, .header_cb = nk_session_audio_header, .frame_cb = nk_session_audio };
    chiaki_session_set_audio_sink(&s->session, &audio);
    if (c->dualsense) {
        ChiakiAudioSink haptics = { .user = s, .header_cb = NULL, .frame_cb = nk_session_haptics };
        chiaki_session_set_haptics_sink(&s->session, &haptics);
    }
    ChiakiCtrlDisplaySink display = { .user = s, .cantdisplay_cb = nk_session_cant_display };
    chiaki_session_ctrl_set_display_sink(&s->session, &display);
    // The microphone encoder, ready before the stream starts (as chiaki-ng does): 10 ms of 48 kHz stereo a frame.
    chiaki_opus_encoder_init(&s->encoder, &s->log);
    ChiakiAudioHeader mic;
    chiaki_audio_header_set(&mic, 2, 16, 48000, 480);
    chiaki_opus_encoder_header(&mic, &s->encoder, &s->session);
    s->encoder_ready = s->encoder.opus_encoder != NULL && s->encoder.audio_sender != NULL;

    err = chiaki_session_start(&s->session);
    if (err != CHIAKI_ERR_SUCCESS) {
        if (error) snprintf(error, error_size, "Couldn't start the session: %s.", chiaki_error_string(err));
        chiaki_session_fini(&s->session);
        chiaki_opus_encoder_fini(&s->encoder);
        pthread_mutex_destroy(&s->mic_lock);
        pthread_mutex_destroy(&s->motion_lock);
        nk_ps_psn_release(s->psn);
        free(s->address); free(s);
        return NULL;
    }
    s->started = true;
    return s;
}

void nk_ps_session_stop(nk_ps_session *s) {
    if (!s || !s->started) return;
    if (!__atomic_exchange_n(&s->stopped, true, __ATOMIC_SEQ_CST)) chiaki_session_stop(&s->session);
}

void nk_ps_session_free(nk_ps_session *s) {
    if (!s) return;
    if (s->started) {
        nk_ps_session_stop(s);
        chiaki_session_join(&s->session);
    }
    pthread_mutex_lock(&s->mic_lock);
    s->encoder_ready = false;
    pthread_mutex_unlock(&s->mic_lock);
    chiaki_session_fini(&s->session);       // ends the PSN session too, over the internet
    chiaki_opus_encoder_fini(&s->encoder);
    pthread_mutex_destroy(&s->mic_lock);
    pthread_mutex_destroy(&s->motion_lock);
    nk_ps_psn_release(s->psn);
    free(s->address);
    free(s);
}

void nk_ps_set_controller(nk_ps_session *s, const nk_ps_controller *c) {
    if (!s || !c) return;
    ChiakiControllerState st;
    chiaki_controller_state_set_idle(&st);
    st.buttons = c->buttons & 0xffff;
    st.l2_state = c->l2;
    st.r2_state = c->r2;
    st.left_x = c->lx; st.left_y = c->ly;
    st.right_x = c->rx; st.right_y = c->ry;
    for (int i = 0; i < CHIAKI_CONTROLLER_TOUCHES_MAX; i++) {
        st.touches[i].id = c->touch_id[i] < 0 ? -1 : (int8_t)(c->touch_id[i] & 0x7f);
        st.touches[i].x = c->touch_x[i];
        st.touches[i].y = c->touch_y[i];
    }
    // L2 and R2 go as their analog values only (the feedback history reports them from those).
    pthread_mutex_lock(&s->motion_lock);
    if (c->motion) {
        chiaki_orientation_tracker_update(&s->orientation, c->gyro_x, c->gyro_y, c->gyro_z, c->accel_x, c->accel_y, c->accel_z,
                                          &s->accel_zero, false, (uint32_t)chiaki_time_now_monotonic_us());
    }
    // The last motion stays in the state (a button change doesn't zero the gyro); the orientation goes with it.
    chiaki_orientation_tracker_apply_to_controller_state(&s->orientation, &st);
    pthread_mutex_unlock(&s->motion_lock);
    chiaki_session_set_controller_state(&s->session, &st);
}

void nk_ps_reset_motion(nk_ps_session *s) {
    if (!s) return;
    pthread_mutex_lock(&s->motion_lock);
    chiaki_orientation_tracker_init(&s->orientation);
    pthread_mutex_unlock(&s->motion_lock);
}

void nk_ps_request_key_frame(nk_ps_session *s) { if (s) chiaki_session_request_idr(&s->session); }

void nk_ps_set_login_pin(nk_ps_session *s, const char *pin) {
    if (!s || !pin) return;
    chiaki_session_set_login_pin(&s->session, (const uint8_t *)pin, strlen(pin));
}

void nk_ps_go_home(nk_ps_session *s) { if (s) chiaki_session_go_home(&s->session); }
void nk_ps_sleep(nk_ps_session *s) { if (s) chiaki_session_goto_bed(&s->session); }
void nk_ps_keyboard_text(nk_ps_session *s, const char *text) { if (s && text) chiaki_session_keyboard_set_text(&s->session, text); }
void nk_ps_keyboard_accept(nk_ps_session *s) { if (s) chiaki_session_keyboard_accept(&s->session); }
void nk_ps_keyboard_reject(nk_ps_session *s) { if (s) chiaki_session_keyboard_reject(&s->session); }

void nk_ps_mic_connect(nk_ps_session *s) {
    if (!s) return;
    pthread_mutex_lock(&s->mic_lock);
    bool first = !s->mic_connected && s->encoder_ready;
    if (first) s->mic_connected = true;
    pthread_mutex_unlock(&s->mic_lock);
    if (first) chiaki_session_connect_microphone(&s->session);
}

void nk_ps_mic_mute(nk_ps_session *s, bool muted) {
    if (!s) return;
    pthread_mutex_lock(&s->mic_lock);
    bool connected = s->mic_connected;
    s->mic_muted = muted;
    pthread_mutex_unlock(&s->mic_lock);
    if (connected) chiaki_session_toggle_microphone(&s->session, muted);
}

void nk_ps_mic_pcm(nk_ps_session *s, const int16_t *pcm) {
    if (!s || !pcm) return;
    pthread_mutex_lock(&s->mic_lock);
    if (s->encoder_ready && s->mic_connected && !s->mic_muted) {
        int16_t frame[480 * 2];
        memcpy(frame, pcm, sizeof frame);
        chiaki_opus_encoder_frame(frame, &s->encoder);
    }
    pthread_mutex_unlock(&s->mic_lock);
}

uint64_t nk_ps_rtt_us(nk_ps_session *s) { return s ? s->session.rtt_us : 0; }

// MARK: Self tests

int nk_ps_selftest_ecdh(void) {
    if (nk_ps_init() != 0) return -1;
    // A key pair and a peer's public key from an independent implementation, with the secret it computed.
    static const uint8_t a_priv[] = {140,144,237,10,219,62,60,144,73,225,200,4,66,119,41,144,56,225,168,193,82,23,29,58,179,238,233,22,158,211,222,189};
    static const uint8_t a_pub[] = {4,189,187,205,164,110,145,99,215,117,31,192,232,118,121,37,176,143,119,248,200,228,113,168,23,184,38,29,158,15,140,226,147,41,42,37,153,21,154,143,5,196,88,171,188,83,173,201,11,104,90,55,152,187,78,53,103,8,161,171,93,139,16,120,101};
    static const uint8_t b_pub[] = {4,130,79,68,82,244,75,122,22,223,228,252,255,238,129,131,103,209,82,212,126,93,185,173,130,106,248,240,43,73,100,228,55,50,217,69,151,11,20,103,12,66,158,107,241,11,140,121,32,139,213,144,17,238,11,80,213,248,213,230,17,137,254,43,43};
    static const uint8_t secret[] = {147,188,174,106,38,10,161,7,66,198,15,98,206,188,102,135,1,224,56,148,154,180,106,99,17,58,119,242,237,165,207,177};
    int rc = 0;
    ChiakiECDH e, x, y;
    if (chiaki_ecdh_init(&e) != CHIAKI_ERR_SUCCESS) return 1;
    uint8_t out[32], pk[128], sig[32], hk[16] = {0};
    size_t pks = sizeof pk, ss = sizeof sig;
    if (chiaki_ecdh_set_local_key(&e, a_priv, 32, a_pub, 65) != CHIAKI_ERR_SUCCESS) rc = 2;
    else if (chiaki_ecdh_derive_secret(&e, out, b_pub, 65, NULL, NULL, 0) != CHIAKI_ERR_SUCCESS || memcmp(out, secret, 32)) rc = 3;
    else if (chiaki_ecdh_get_local_pub_key(&e, pk, &pks, hk, sig, &ss) != CHIAKI_ERR_SUCCESS || pks != 65 || memcmp(pk, a_pub, 65)) rc = 4;
    chiaki_ecdh_fini(&e);
    if (rc) return rc;
    if (chiaki_ecdh_init(&x) != CHIAKI_ERR_SUCCESS) return 5;
    if (chiaki_ecdh_init(&y) != CHIAKI_ERR_SUCCESS) { chiaki_ecdh_fini(&x); return 5; }
    uint8_t px[128], py[128], s1[32], s2[32];
    size_t sx = sizeof px, sy = sizeof py;
    ss = sizeof sig;
    if (chiaki_ecdh_get_local_pub_key(&x, px, &sx, hk, sig, &ss) || chiaki_ecdh_get_local_pub_key(&y, py, &sy, hk, sig, &ss)) rc = 6;
    else if (chiaki_ecdh_derive_secret(&x, s1, py, sy, NULL, NULL, 0) || chiaki_ecdh_derive_secret(&y, s2, px, sx, NULL, NULL, 0)) rc = 7;
    else if (memcmp(s1, s2, 32)) rc = 8;
    chiaki_ecdh_fini(&x);
    chiaki_ecdh_fini(&y);
    return rc;
}
