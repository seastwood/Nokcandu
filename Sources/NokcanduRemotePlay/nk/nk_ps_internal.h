// Nokcandu Streams: what the wrapper's files share (not seen by Swift).
// SPDX-License-Identifier: GPL-3.0-only
#ifndef NOKCANDU_PS_INTERNAL_H
#define NOKCANDU_PS_INTERNAL_H

#include "../include/NokcanduRemotePlay.h"

#include <netinet/in.h>
#include <arpa/inet.h>
#include <chiaki/log.h>
#include <chiaki/remote/holepunch.h>     // needs INET6_ADDRSTRLEN from the two above

#include <stddef.h>

typedef struct {
    nk_ps_log_fn fn;
    void *ctx;
} nk_log_target;

void nk_log_setup(ChiakiLog *log, nk_log_target *target, nk_ps_log_fn fn, void *ctx);
void nk_copy(char *dst, size_t size, const char *src);

/// A session takes the PSN connection's hole-punching session (it ends it when the stream ends) and keeps the
/// connection itself, whose log the hole punching goes on writing to, until then.
ChiakiHolepunchSession nk_ps_psn_take(nk_ps_psn *p);
/// Frees what's left of a connection whose hole-punching session was taken.
void nk_ps_psn_release(nk_ps_psn *p);
/// Added to holepunch.c by Nokcandu: UPnP found the router.
bool nk_holepunch_session_upnp_found(ChiakiHolepunchSession session);

#endif
