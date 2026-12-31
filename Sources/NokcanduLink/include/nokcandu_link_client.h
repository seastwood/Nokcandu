// SPDX-License-Identifier: GPL-3.0-only
// A small client for the Nokcandu link protocol (nokcandu_link.h): connects, says hello, receives the state
// socket and hands decoded messages to callbacks. It never blocks and starts no threads: call nkl_client_poll from
// the connector's own loop (for Tsuki, the controller poll). Not thread safe; serialize calls on one client.
#ifndef NOKCANDU_LINK_CLIENT_H
#define NOKCANDU_LINK_CLIENT_H
#include <stddef.h>
#include <stdint.h>
#include "nokcandu_link.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct nkl_client nkl_client;

typedef struct {
    void *ctx;
    /// The session started (1) or ended (0). After an end, forget every slot and release what the session held.
    void (*session)(void *ctx, int connected, const nkl_welcome *welcome);
    void (*devices)(void *ctx, const nkl_devices *devices);
    void (*pad)(void *ctx, const nkl_pad *pad);
    void (*profile)(void *ctx, const nkl_profile *profile);
    void (*event)(void *ctx, const nkl_event *event);
    /// Nokcandu refused the connection; the client waits longer before trying again.
    void (*refused)(void *ctx, const nkl_refused *refused);
} nkl_callbacks;

/// The socket path: $NOKCANDU_LINK_SOCKET when set (tests), else /tmp/nokcandu-<uid>/link-1.sock. Returns 0, or −1
/// when the buffer is too small.
int nkl_socket_path(char *out, size_t capacity);

nkl_client *nkl_client_create(const nkl_hello *hello, nkl_callbacks callbacks);
void nkl_client_destroy(nkl_client *c);
/// Connects when needed (at most once per retry interval), reads everything waiting on both sockets and calls the
/// callbacks. now_ms is any monotonic clock in milliseconds. Returns 1 while a session is open, else 0.
int nkl_client_poll(nkl_client *c, uint64_t now_ms);
/// Tells Nokcandu what the connector can take now (NKL_ROLE_*). Sent at once when connected, else with the hello.
void nkl_client_set_roles(nkl_client *c, uint32_t roles);
/// Sends feedback on the state socket. Returns 0 when sent, −1 when not connected or the buffer is full.
int nkl_client_feedback(nkl_client *c, const nkl_feedback *f);
int nkl_client_connected(const nkl_client *c);

#ifdef __cplusplus
}
#endif
#endif
