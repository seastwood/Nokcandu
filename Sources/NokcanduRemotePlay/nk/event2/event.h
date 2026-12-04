// Nokcandu Streams: the few libevent calls chiaki-ng's hole punching uses (src/remote/holepunch.c, waiting for the
// first of several UDP sockets to have something to read), on poll(2) instead of the whole of libevent.
// Same names and meanings as libevent 2.1 for what is here; nothing else of libevent is provided.
// SPDX-License-Identifier: GPL-3.0-only
#ifndef NOKCANDU_EVENT2_EVENT_H
#define NOKCANDU_EVENT2_EVENT_H

#include <sys/time.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef int evutil_socket_t;

#define EV_TIMEOUT 0x01
#define EV_READ 0x02
#define EV_WRITE 0x04
#define EV_PERSIST 0x10

struct event_base;
struct event;
typedef void (*event_callback_fn)(evutil_socket_t fd, short events, void *arg);

struct event_base *event_base_new(void);
void event_base_free(struct event_base *base);
/// Runs until event_base_loopexit's time passes or it's called from a callback (with NULL), or nothing is added.
/// 0 when it ended that way, -1 on an error.
int event_base_dispatch(struct event_base *base);
/// Ends the next (or the running) dispatch after `tv`, or straight away with NULL.
int event_base_loopexit(struct event_base *base, const struct timeval *tv);

struct event *event_new(struct event_base *base, evutil_socket_t fd, short what, event_callback_fn cb, void *arg);
/// Adds the event to its base (the timeout isn't supported here: pass NULL).
int event_add(struct event *ev, const struct timeval *timeout);
int event_del(struct event *ev);
void event_free(struct event *ev);

#ifdef __cplusplus
}
#endif
#endif
