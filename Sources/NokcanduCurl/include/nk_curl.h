// Nokcandu Streams: curl as Remote Play over the internet uses it (chiaki-ng's PSN code), built with Nokcandu's
// Mbed TLS. Mbed TLS has no certificate store of its own, so every handle gets the Mac's trusted roots.
// SPDX-License-Identifier: GPL-3.0-only
#ifndef NOKCANDU_CURL_H
#define NOKCANDU_CURL_H

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// curl_easy_init with the Mac's trusted root certificates (the system's anchors) and TLS 1.2 (see nk_curl.c).
void *nk_curl_easy_init(void);
/// The same for a handle made elsewhere.
void nk_curl_configure(void *curl);
/// How many trusted roots were found on this Mac (0 if none could be read: HTTPS then fails to verify).
size_t nk_curl_root_count(void);
/// Whether this curl has what PSN needs: WebSockets (ws, wss) and Mbed TLS. Fills `info` with curl's version line.
bool nk_curl_ready(char *info, size_t info_size);
/// An HTTPS request to `url` (GET, body discarded), checking the server's certificate against the Mac's roots.
/// 0 when it answered, 1 when it couldn't be reached (no network, name not found), 2 when its certificate wasn't
/// trusted, 3 for anything else; `error` gets curl's reason.
int nk_curl_check_https(const char *url, char *error, size_t error_size);

#ifdef __cplusplus
}
#endif
#endif
