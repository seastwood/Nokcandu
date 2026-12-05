// Nokcandu Streams: what the wrapper's files share (not seen by Swift).
// SPDX-License-Identifier: GPL-3.0-only
#ifndef NOKCANDU_PS_INTERNAL_H
#define NOKCANDU_PS_INTERNAL_H

#include "../include/NokcanduRemotePlay.h"

#include <netinet/in.h>
#include <arpa/inet.h>     // INET6_ADDRSTRLEN, which chiaki's session and regist headers need
#include <chiaki/log.h>

#include <stddef.h>

typedef struct {
    nk_ps_log_fn fn;
    void *ctx;
} nk_log_target;

void nk_log_setup(ChiakiLog *log, nk_log_target *target, nk_ps_log_fn fn, void *ctx);
void nk_copy(char *dst, size_t size, const char *src);

#endif
