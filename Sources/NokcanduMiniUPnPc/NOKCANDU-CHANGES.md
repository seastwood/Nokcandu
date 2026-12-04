# Nokcandu's copy of miniupnpc

For PlayStation Remote Play over the internet: where the router allows UPnP, chiaki-ng's PSN code asks it for a temporary UDP port mapping (removed when the stream ends), which helps the two ends reach each other.

- miniupnpc 2.2.8 (the release chiaki-ng's build fetches). Licence: BSD 3-clause (`LICENSE`). Thank you to Thomas Bernard and the MiniUPnP contributors.
- The library's sources (`src/`) and public headers (`include/miniupnpc/`, as chiaki-ng includes them); no tests or programs.

## Changes from miniupnpc

1. `src/miniupnpcstrings.h` is written from `miniupnpcstrings.h.cmake` (OS "Darwin", version 2.2.8).
2. Nothing in miniupnpc's own files is changed.
