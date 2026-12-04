# Nokcandu's copy of json-c

For PlayStation Remote Play over the internet: chiaki-ng's PSN code reads PlayStation Network's answers with json-c.

- json-c 0.17 (`json-c-0.17-20230812`, the release chiaki-ng's build fetches). Licence: MIT (`COPYING`). Thank you to the json-c developers.
- The library's sources and headers only (no tests, apps or JSON patch). Public headers are under `include/json-c/`, as chiaki-ng includes them.

## Changes from json-c

1. `config.h`, `include/json-c/json_config.h` and `include/json-c/json.h` are written by hand for macOS (CMake generates them upstream); `json.h` includes `json_pointer.h` and not `json_patch.h`.
2. Nothing in json-c's own files is changed.
