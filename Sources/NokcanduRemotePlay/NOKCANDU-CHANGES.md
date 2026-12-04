# Nokcandu's copy of chiaki-ng's library

PlayStation Remote Play (PS5 and PS4) for Nokcandu Streams. From **chiaki-ng** (https://github.com/chiaki-ng/chiaki-ng), the community continuation of Chiaki by Florian Märkl and contributors, maintained by Street Pea and contributors. Thank you to everyone who worked out and keeps up the Remote Play protocol.

- chiaki-ng commit `43728af2e639fecb8a7af1cd68c29820a40de973` (November 3, 2026, after v1.10.1): `lib/` only (not its app). Licence: AGPL-3.0-only with an OpenSSL linking exception (`licenses/`). Nokcandu is GPL-3.0, which may be combined with AGPL-3.0 code (GPL-3.0 §13).
- nanopb `160d4f09` (zlib licence), Jerasure `505ccb4b` and GF-Complete `fa54a467` (BSD 3-clause), as chiaki-ng pins them.
- `chiaki/proto/takion.pb.c/.h` are generated from `takion.proto` with nanopb's generator (`protoc -o takion.pb takion.proto`, then `nanopb_generator.py takion.pb`); regenerate them when updating.

Not endorsed or certified by Sony Interactive Entertainment.

## Changes from chiaki-ng

1. **Mbed TLS 3.6** (Nokcandu's copy is 3.6.2; chiaki-ng's Mbed TLS path targets 2.28):
   - `include/chiaki/ecdh.h`, `src/ecdh.c`: the key pair is kept as public Mbed TLS types (group, private key, public key) instead of `mbedtls_ecdh_context`'s fields, which are private in 3.x. The entropy source now lives as long as the random generator that reseeds from it (it was freed right after seeding). `chiaki_ecdh_set_local_key` keeps the given public key and checks both keys (it generated a new key pair). The derived secret's temporaries are local. Checked against an independent secp256k1 implementation (`nk_ps_selftest_ecdh`, run by Nokcandu's tests).
   - `src/gkcrypt.c`: `mbedtls_gcm_starts` takes four arguments in 3.x.
   - `include/chiaki/common.h`: `CHIAKI_LIB_ENABLE_MBEDTLS` is defined there, so every file agrees on `ChiakiECDH`'s layout.
   chiaki-ng's own library tests (106) pass with these changes (built with Mbed TLS 3.6.2 and run on Linux, December 4, 2026).
2. `nk/opus/opus.h` points Chiaki's `<opus/opus.h>` at Nokcandu's Opus.
3. `chiaki/include/chiaki/config.h` is written by hand (Opus on; FFmpeg and Raspberry Pi decoders off); `ffmpegdecoder`, `pidecoder` and `aia_openssl` aren't included.
4. Internet sessions (PSN): `src/remote/holepunch.c` and `src/aia.c` include `nk_curl_hook.h` after `<curl/curl.h>`, so every curl handle they make trusts the Mac's root certificates (Nokcandu's curl uses Mbed TLS, which has no store of its own; see `Sources/NokcanduCurl`). curl, json-c and miniupnpc are Nokcandu's own copies (`Sources/NokcanduCurl`, `NokcanduJSONC`, `NokcanduMiniUPnPc`). libevent isn't: `nk/event2/event.h` and `nk/nk_event.c` provide the seven calls `holepunch.c` makes (waiting for the first of several UDP sockets to be readable) on `poll(2)`.
5. `src/remote/holepunch.c`, `chiaki_holepunch_session_fini`: frees the session, its notification queue and its stop mutex, which upstream never did (about 1 KB per internet session; found with AddressSanitizer).
6. `src/remote/holepunch.c`, `upnp_add_udp_port_mapping`: the router's UPnP port mapping has a one-day lease instead of a permanent one (upstream's "0"), so a mapping left by a crash or a forced quit expires on its own; routers that only accept permanent mappings (error 725) still get one. Named "Nokcandu Remote Play" so it's recognisable in the router's list.
7. `src/remote/holepunch.c`: `nk_holepunch_session_upnp_found` added at the end (whether UPnP found the router), for Nokcandu's network check.

## Nokcandu's wrapper

`nk/nk_ps.c` (consoles, registration, sessions), `nk/nk_ps_psn.c` (over the internet: the account's consoles, PSN connection, cancelling, self tests) and `nk/nk_ps_internal.h`; Swift sees only `include/NokcanduRemotePlay.h`.

## Updating

Replace `chiaki/` from a newer chiaki-ng, re-apply the changes above (each is marked "Nokcandu" in the code), regenerate the protobuf files, update the commit here and in `nk_ps_library_version`, and run Nokcandu's tests.
