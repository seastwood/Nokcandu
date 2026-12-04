// Nokcandu Streams: included by chiaki-ng's PSN code (holepunch.c, aia.c) right after <curl/curl.h>, so every
// curl handle it makes trusts the Mac's root certificates (Mbed TLS has no store of its own). See nk_curl.c.
// SPDX-License-Identifier: GPL-3.0-only
#ifndef NOKCANDU_CURL_HOOK_H
#define NOKCANDU_CURL_HOOK_H
#include <nk_curl.h>
#define curl_easy_init() ((CURL *)nk_curl_easy_init())
#endif
