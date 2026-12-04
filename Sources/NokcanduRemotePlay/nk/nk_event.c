// Nokcandu Streams: the libevent calls chiaki-ng's hole punching uses, on poll(2). See event2/event.h.
// SPDX-License-Identifier: GPL-3.0-only
#include "event2/event.h"

#include <errno.h>
#include <poll.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

struct event {
    struct event_base *base;
    evutil_socket_t fd;
    short what;
    event_callback_fn cb;
    void *arg;
    bool added;
};

struct event_base {
    struct event **events;
    size_t count, capacity;
    bool exit_now;
    bool has_deadline;
    struct timespec deadline;
};

static struct timespec nk_now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t;
}

struct event_base *event_base_new(void) { return calloc(1, sizeof(struct event_base)); }

void event_base_free(struct event_base *base) {
    if (!base) return;
    // Events still added belong to the caller (event_free); they only lose their base.
    for (size_t i = 0; i < base->count; i++) { base->events[i]->added = false; base->events[i]->base = NULL; }
    free(base->events);
    free(base);
}

int event_base_loopexit(struct event_base *base, const struct timeval *tv) {
    if (!base) return -1;
    if (!tv) { base->exit_now = true; return 0; }
    struct timespec t = nk_now();
    t.tv_sec += tv->tv_sec;
    t.tv_nsec += (long)tv->tv_usec * 1000;
    while (t.tv_nsec >= 1000000000L) { t.tv_sec++; t.tv_nsec -= 1000000000L; }
    base->deadline = t;
    base->has_deadline = true;
    return 0;
}

struct event *event_new(struct event_base *base, evutil_socket_t fd, short what, event_callback_fn cb, void *arg) {
    if (!base || fd < 0 || !cb) return NULL;
    struct event *ev = calloc(1, sizeof *ev);
    if (!ev) return NULL;
    ev->base = base; ev->fd = fd; ev->what = what; ev->cb = cb; ev->arg = arg;
    return ev;
}

int event_add(struct event *ev, const struct timeval *timeout) {
    if (!ev || !ev->base || timeout) return -1;
    if (ev->added) return 0;
    struct event_base *b = ev->base;
    if (b->count == b->capacity) {
        size_t cap = b->capacity ? b->capacity * 2 : 8;
        struct event **grown = realloc(b->events, cap * sizeof *grown);
        if (!grown) return -1;
        b->events = grown; b->capacity = cap;
    }
    b->events[b->count++] = ev;
    ev->added = true;
    return 0;
}

int event_del(struct event *ev) {
    if (!ev) return -1;
    if (!ev->added || !ev->base) { ev->added = false; return 0; }
    struct event_base *b = ev->base;
    for (size_t i = 0; i < b->count; i++) {
        if (b->events[i] == ev) { memmove(&b->events[i], &b->events[i + 1], (b->count - i - 1) * sizeof *b->events); b->count--; break; }
    }
    ev->added = false;
    return 0;
}

void event_free(struct event *ev) {
    if (!ev) return;
    event_del(ev);
    free(ev);
}

/// Milliseconds until the base's deadline (0 if passed), or -1 with none.
static int nk_wait_ms(struct event_base *b) {
    if (!b->has_deadline) return -1;
    struct timespec n = nk_now();
    long long ms = (long long)(b->deadline.tv_sec - n.tv_sec) * 1000 + (b->deadline.tv_nsec - n.tv_nsec) / 1000000;
    if (ms <= 0) return 0;
    return ms > 0x7fffffff ? 0x7fffffff : (int)ms;
}

int event_base_dispatch(struct event_base *base) {
    if (!base) return -1;
    struct pollfd *fds = NULL;
    struct event **ready = NULL;
    short *kinds = NULL;
    int result = 0;
    for (;;) {
        bool exit_after = base->exit_now;
        if (base->count == 0 && !base->has_deadline && !exit_after) { result = 1; break; }    // nothing to wait for
        size_t n = base->count;
        if (n) {
            struct pollfd *f = realloc(fds, n * sizeof *fds);
            struct event **r = realloc(ready, n * sizeof *ready);
            short *k = realloc(kinds, n * sizeof *kinds);
            if (f) fds = f;
            if (r) ready = r;
            if (k) kinds = k;
            if (!f || !r || !k) { result = -1; break; }
        }
        for (size_t i = 0; i < n; i++) {
            fds[i].fd = base->events[i]->fd;
            fds[i].events = (short)(((base->events[i]->what & EV_READ) ? POLLIN : 0) | ((base->events[i]->what & EV_WRITE) ? POLLOUT : 0));
            fds[i].revents = 0;
        }
        int wait = exit_after ? 0 : nk_wait_ms(base);
        int got = poll(n ? fds : NULL, (nfds_t)n, wait);
        if (got < 0) {
            if (errno == EINTR) continue;
            result = -1; break;
        }
        // Callbacks may add or remove events: take the ready ones first, then call them.
        size_t nready = 0;
        for (size_t i = 0; i < n && got > 0; i++) {
            if (!fds[i].revents) continue;
            ready[nready] = base->events[i];
            short k = 0;
            if (fds[i].revents & (POLLIN | POLLERR | POLLHUP | POLLNVAL)) k |= EV_READ;
            if (fds[i].revents & (POLLOUT | POLLERR | POLLHUP)) k |= EV_WRITE;
            kinds[nready] = (short)(k & base->events[i]->what);
            nready++;
        }
        for (size_t i = 0; i < nready; i++) {
            struct event *ev = ready[i];
            if (!ev->added) continue;
            if (!(ev->what & EV_PERSIST)) event_del(ev);
            ev->cb(ev->fd, kinds[i], ev->arg);
        }
        if (base->exit_now || exit_after) { result = 0; break; }
        if (base->has_deadline && nk_wait_ms(base) == 0) { result = 0; break; }
    }
    // A dispatch's exit (timed or not) is used up when it returns: the next one sets its own.
    base->exit_now = false;
    base->has_deadline = false;
    free(fds);
    free(ready);
    free(kinds);
    return result;
}
