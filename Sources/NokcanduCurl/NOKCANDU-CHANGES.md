# Nokcandu's copy of curl

For PlayStation Remote Play over the internet: chiaki-ng's PSN code (`NokcanduRemotePlay/chiaki/src/remote/holepunch.c`) talks to PlayStation Network over HTTPS and a WebSocket with libcurl. macOS's own libcurl can't be relied on for WebSockets, so Nokcandu builds curl itself, as chiaki-ng does.

- curl commit `75a2079d5c28debb2eaa848ca9430f1fe0d7844c` (8.11.1-DEV, December 11, 2024): the commit chiaki-ng pins (`third-party/curl`). Licence: the curl licence (`COPYING`, MIT-style). Thank you to Daniel Stenberg and everyone who works on curl.
- Only the library (`lib/`, the sources and headers its `Makefile.inc` lists, plus `vssh/ssh.h` and `setup-win32.h`, which other headers include) and its public headers (`include/curl/`).

## Changes from curl

1. `lib/curl_config.h` is written by hand for macOS 14 and later (arm64 and x86_64) in place of the one CMake generates: HTTP only (HTTPS, WS and WSS), static, Mbed TLS (Nokcandu's 3.6 copy), POSIX threads for name resolution, IPv6. No compression, IDN, HTTP/2, HTTP/3, SSH, cookies-file, HSTS, alt-svc or certificate bundle search.
2. Nothing in curl's own files is changed.

## Nokcandu's additions

- `nk/nk_curl.c`, `include/nk_curl.h`: Mbed TLS has no certificate store, so every handle chiaki-ng makes is given the Mac's trusted root certificates (`SecTrustCopyAnchorCertificates`, as PEM through `CURLOPT_CAINFO_BLOB`), and TLS 1.2 (Nokcandu's Mbed TLS is built without its threading layer; TLS 1.3 goes through its shared PSA key store). chiaki-ng's files include `nk_curl_hook.h`, which makes their `curl_easy_init()` this one.
- Self tests: `nk_ps_selftest_psn` (WebSockets and Mbed TLS built in, roots found) and `nk_ps_selftest_https` (a real HTTPS request trusting the Mac's roots), run by Nokcandu's tests.

## Updating

Take a newer curl's `lib/` and `include/curl/` (the files `lib/Makefile.inc` lists), compare `lib/curl_config.h.cmake` with the hand-written `curl_config.h` for new settings, and run Nokcandu's tests.
