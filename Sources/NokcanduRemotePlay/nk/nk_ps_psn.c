// Nokcandu Streams: Remote Play over the internet, through PlayStation Network (chiaki-ng's hole punching:
// src/remote/holepunch.c). PSN introduces this Mac and the console to each other, both open a way through their
// routers (UDP hole punching, or UPnP where the router allows it), and the stream then goes directly between
// them as on a home network. No port forwarding.
// SPDX-License-Identifier: GPL-3.0-only
#include "nk_ps_internal.h"

#include <chiaki/random.h>

#include <curl/curl.h>
#include <json-c/json_object.h>
#include <json-c/json_pointer.h>
#include <json-c/json_tokener.h>
#include <nk_curl.h>
#include "event2/event.h"

#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

struct nk_ps_psn {
    ChiakiHolepunchSession hp;
    ChiakiLog log;
    nk_log_target target;
    pthread_mutex_t lock;
    bool canceled;
    /// The control path is open: a session can start on it.
    bool connected;
};

// MARK: The account's consoles

int nk_ps_psn_devices(const char *token, bool ps5, nk_ps_psn_device *out, int max, nk_ps_log_fn logfn, void *ctx) {
    if (nk_ps_init() != 0 || !token || !token[0]) return -1;
    ChiakiLog log;
    nk_log_target target;
    nk_log_setup(&log, &target, logfn, ctx);
    ChiakiHolepunchDeviceInfo *list = NULL;
    size_t count = 0;
    ChiakiErrorCode err = chiaki_holepunch_list_devices(token, ps5 ? CHIAKI_HOLEPUNCH_CONSOLE_TYPE_PS5 : CHIAKI_HOLEPUNCH_CONSOLE_TYPE_PS4,
                                                        &list, &count, &log);
    if (err != CHIAKI_ERR_SUCCESS) {
        CHIAKI_LOGE(&log, "PSN: couldn't list the account's consoles: %s", chiaki_error_string(err));
        if (list) chiaki_holepunch_free_device_list(&list);
        return -1;
    }
    int n = 0;
    for (size_t i = 0; i < count && list && n < max && out; i++) {
        nk_ps_psn_device *d = &out[n++];
        memset(d, 0, sizeof *d);
        d->ps5 = list[i].type == CHIAKI_HOLEPUNCH_CONSOLE_TYPE_PS5;
        d->remote_play = list[i].remoteplay_enabled;
        size_t len = strnlen(list[i].device_name, sizeof list[i].device_name);
        memcpy(d->name, list[i].device_name, len < sizeof d->name - 1 ? len : sizeof d->name - 1);
        for (size_t k = 0; k < sizeof list[i].device_uid; k++) snprintf(d->duid + k * 2, 3, "%02x", list[i].device_uid[k]);
    }
    if (list) chiaki_holepunch_free_device_list(&list);
    return n;
}

int nk_ps_psn_client_duid(char *out, size_t size) {
    if (!out || size < CHIAKI_DUID_STR_SIZE) return -1;
    if (nk_ps_init() != 0) return -1;
    size_t n = size;
    return chiaki_holepunch_generate_client_device_uid(out, &n) == CHIAKI_ERR_SUCCESS ? 0 : -1;
}

// MARK: Connecting

nk_ps_psn *nk_ps_psn_open(const char *token, nk_ps_log_fn logfn, void *ctx) {
    if (nk_ps_init() != 0 || !token || !token[0]) return NULL;
    nk_ps_psn *p = calloc(1, sizeof *p);
    if (!p) return NULL;
    pthread_mutex_init(&p->lock, NULL);
    nk_log_setup(&p->log, &p->target, logfn, ctx);
    p->hp = chiaki_holepunch_session_init(token, &p->log);
    if (!p->hp) {
        pthread_mutex_destroy(&p->lock);
        free(p);
        return NULL;
    }
    return p;
}

static bool nk_psn_canceled(nk_ps_psn *p) {
    pthread_mutex_lock(&p->lock);
    bool c = p->canceled;
    pthread_mutex_unlock(&p->lock);
    return c;
}

static int nk_hex(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

int nk_ps_psn_connect(nk_ps_psn *p, const char *console_duid, bool ps5, char *error, size_t error_size) {
    if (error && error_size) error[0] = 0;
    if (!p || !p->hp) { if (error) nk_copy(error, error_size, "Not signed in to PlayStation Network."); return -1; }
    // The console's device ID (32 bytes, as hexadecimal). A PS4's isn't listed by PSN: chiaki-ng sends 32 'A's
    // and learns the console's own ID from PSN's answer.
    uint8_t duid[32];
    if (console_duid && strlen(console_duid) == 64) {
        for (int i = 0; i < 32; i++) {
            int hi = nk_hex(console_duid[i * 2]), lo = nk_hex(console_duid[i * 2 + 1]);
            if (hi < 0 || lo < 0) { if (error) nk_copy(error, error_size, "The console's PSN device ID isn't valid. Set up Remote Play over the internet again."); return -1; }
            duid[i] = (uint8_t)(hi << 4 | lo);
        }
    } else if (!ps5) {
        memset(duid, 'A', sizeof duid);
    } else {
        if (error) nk_copy(error, error_size, "This console isn't linked to your PSN account in Nokcandu yet. Set up Remote Play over the internet on its page.");
        return -1;
    }
    ChiakiHolepunchConsoleType type = ps5 ? CHIAKI_HOLEPUNCH_CONSOLE_TYPE_PS5 : CHIAKI_HOLEPUNCH_CONSOLE_TYPE_PS4;

    // The steps chiaki-ng takes (gui/src/streamsession.cpp, ConnectPsnConnection).
    if (nk_psn_canceled(p)) goto canceled;
    ChiakiErrorCode err = chiaki_holepunch_upnp_discover(p->hp);
    if (err != CHIAKI_ERR_SUCCESS) CHIAKI_LOGW(&p->log, "PSN: UPnP discovery failed (%s); hole punching without it", chiaki_error_string(err));
    if (nk_psn_canceled(p)) goto canceled;
    err = chiaki_holepunch_session_create(p->hp);
    if (err != CHIAKI_ERR_SUCCESS) {
        if (nk_psn_canceled(p)) goto canceled;
        if (error) snprintf(error, error_size, "PlayStation Network didn't start a Remote Play session (%s). Sign in to PSN again on the console's page if this keeps happening.", chiaki_error_string(err));
        return -1;
    }
    if (nk_psn_canceled(p)) goto canceled;
    err = holepunch_session_create_offer(p->hp);
    if (err != CHIAKI_ERR_SUCCESS) {
        if (nk_psn_canceled(p)) goto canceled;
        if (error) snprintf(error, error_size, "Couldn't prepare this Mac's network addresses for the console (%s).", chiaki_error_string(err));
        return -1;
    }
    err = chiaki_holepunch_session_start(p->hp, duid, type);
    if (err != CHIAKI_ERR_SUCCESS) {
        if (nk_psn_canceled(p)) goto canceled;
        if (error) snprintf(error, error_size, "The console didn't join the Remote Play session over PSN (%s). Check that it's on or resting with “Stay Connected to the Internet” on, that Remote Play is enabled on it, and that it's signed in to the same PSN account.", chiaki_error_string(err));
        return -1;
    }
    if (nk_psn_canceled(p)) goto canceled;
    err = chiaki_holepunch_session_punch_hole(p->hp, CHIAKI_HOLEPUNCH_PORT_TYPE_CTRL);
    if (err != CHIAKI_ERR_SUCCESS) {
        if (nk_psn_canceled(p)) goto canceled;
        if (error) snprintf(error, error_size, "Couldn't open a connection through the routers to the console (%s). Some networks (strict NAT, many mobile hotspots and some workplace networks) don't allow it; a VPN to the console's network (such as Tailscale) and This network then works instead.", chiaki_error_string(err));
        return -2;
    }
    pthread_mutex_lock(&p->lock);
    p->connected = true;
    pthread_mutex_unlock(&p->lock);
    return 0;
canceled:
    if (error) nk_copy(error, error_size, "Cancelled.");
    return -1;
}

void nk_ps_psn_set_port_guessing(nk_ps_psn *p, bool on) {
    if (!p || !p->hp) return;
    chiaki_holepunch_session_force_port_guessing(p->hp, on);
}

int nk_ps_psn_check_network(const char *token, nk_ps_psn_network *out, nk_ps_log_fn logfn, void *ctx) {
    if (!out) return -1;
    memset(out, 0, sizeof *out);
    out->port_increment = -1;
    nk_ps_psn *p = nk_ps_psn_open(token, logfn, ctx);
    if (!p) { out->failed_step = 1; nk_copy(out->error, sizeof out->error, "PlayStation Network didn't take the sign-in."); return -1; }
    int rc = 0;
    ChiakiErrorCode err = chiaki_holepunch_upnp_discover(p->hp);
    out->upnp = err == CHIAKI_ERR_SUCCESS && nk_holepunch_session_upnp_found(p->hp);
    err = chiaki_holepunch_session_create(p->hp);
    if (err != CHIAKI_ERR_SUCCESS) {
        out->failed_step = 2;
        snprintf(out->error, sizeof out->error, "PlayStation Network didn't make a Remote Play session (%s).", chiaki_error_string(err));
        rc = -1;
    } else {
        err = holepunch_session_create_offer(p->hp);
        if (err != CHIAKI_ERR_SUCCESS) {
            out->failed_step = 3;
            snprintf(out->error, sizeof out->error, "This Mac's address on the internet couldn't be found (%s): outgoing UDP may be blocked on this network.", chiaki_error_string(err));
            rc = -1;
        }
        int32_t inc = -1;
        bool random = false;
        if (chiaki_holepunch_session_get_stun_allocation(p->hp, &inc, &random)) { out->port_increment = inc; out->random_ports = random; }
    }
    nk_ps_psn_free(p);       // deletes the PSN session and any UPnP mapping
    return rc;
}

void nk_ps_psn_cancel(nk_ps_psn *p) {
    if (!p) return;
    pthread_mutex_lock(&p->lock);
    p->canceled = true;
    ChiakiHolepunchSession hp = p->hp;
    if (hp) chiaki_holepunch_main_thread_cancel(hp, true);
    pthread_mutex_unlock(&p->lock);
}

void nk_ps_psn_free(nk_ps_psn *p) {
    if (!p) return;
    if (p->hp) chiaki_holepunch_session_fini(p->hp);
    nk_ps_psn_release(p);
}

ChiakiHolepunchSession nk_ps_psn_take(nk_ps_psn *p) {
    if (!p) return NULL;
    pthread_mutex_lock(&p->lock);
    // Only once connected: a session's first step reads the control path's socket.
    ChiakiHolepunchSession hp = p->connected ? p->hp : NULL;
    if (hp) p->hp = NULL;
    pthread_mutex_unlock(&p->lock);
    return hp;
}

void nk_ps_psn_release(nk_ps_psn *p) {
    if (!p) return;
    pthread_mutex_destroy(&p->lock);
    free(p);
}

// MARK: Self tests

typedef struct { struct event_base *base; int fired; } nk_selftest_loop;

static void nk_selftest_ready_cb(evutil_socket_t fd, short what, void *arg) {
    (void)fd; (void)what;
    nk_selftest_loop *t = arg;
    t->fired++;
    event_base_loopexit(t->base, NULL);
}

int nk_ps_selftest_psn(char *info, size_t info_size) {
    if (info && info_size) info[0] = 0;
    if (nk_ps_init() != 0) return 1;
    // curl: WebSockets and Mbed TLS built in, and the Mac's roots readable.
    if (!nk_curl_ready(info, info_size)) return 2;
    if (nk_curl_root_count() == 0) return 3;
    // json-c, with the JSON pointers the PSN code reads answers with.
    json_object *j = json_tokener_parse("{\"body\":{\"data\":{\"members\":[{\"deviceUniqueId\":\"abc\"}]}},\"n\":7}");
    if (!j) return 4;
    json_object *v = NULL;
    int rc = 0;
    if (json_pointer_get(j, "/body/data/members/0/deviceUniqueId", &v) != 0 || !v || strcmp(json_object_get_string(v), "abc")) rc = 5;
    json_object_put(j);
    if (rc) return rc;
    // The event loop: a readable socket ends the wait at once; with nothing to read, the time limit does.
    int fds[2];
    if (socketpair(AF_UNIX, SOCK_DGRAM, 0, fds) != 0) return 6;
    nk_selftest_loop t = { event_base_new(), 0 };
    struct event *ev = t.base ? event_new(t.base, fds[0], EV_READ | EV_PERSIST, nk_selftest_ready_cb, &t) : NULL;
    if (!ev || event_add(ev, NULL) != 0) rc = 7;
    if (!rc) {
        struct timeval tv = { 0, 30000 };
        event_base_loopexit(t.base, &tv);
        if (event_base_dispatch(t.base) != 0 || t.fired != 0) rc = 8;
    }
    if (!rc) {
        char byte = 1;
        if (write(fds[1], &byte, 1) != 1) rc = 9;
        struct timeval tv = { 5, 0 };
        event_base_loopexit(t.base, &tv);
        if (!rc && (event_base_dispatch(t.base) != 0 || t.fired != 1)) rc = 10;
    }
    if (ev) event_free(ev);
    if (t.base) event_base_free(t.base);
    close(fds[0]); close(fds[1]);
    if (rc) return rc;
    // A client ID of PSN's form.
    char duid[CHIAKI_DUID_STR_SIZE];
    if (nk_ps_psn_client_duid(duid, sizeof duid) != 0 || strlen(duid) != 48 || strncmp(duid, DUID_PREFIX, 16)) return 11;
    return 0;
}

int nk_ps_selftest_https(const char *url, char *error, size_t error_size) {
    if (nk_ps_init() != 0) return 3;
    return nk_curl_check_https(url, error, error_size);
}
