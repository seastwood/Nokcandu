#!/bin/bash
# Prepare the full-SDL controller bus on a fresh CI runner. Downloads stay in build/.
set -euo pipefail
# The CI build only needs SDL2 from the Sikarugir template to link the controller driver against. 1.0.24 was
# replaced upstream by 1.0.30 on December 10, 2026; the app's own validated runtime is pinned separately (Setup.swift).
cd "$(dirname "$0")/../.."
WINE_VERSION=11.0 bash Engine/winemac/build.sh
if [ -z "${SDL2_LIBRARY_DIR:-}" ]; then
  controllerCache="$PWD/build/controller-hid-runtime"
  controllerArchive="$controllerCache/Template-1.0.30.tar.xz"
  mkdir -p "$controllerCache"
  controllerSHA=addfb59e7eebf19a8a5cd119f968c73c6ab81ef0b3f6b47d4ebc74383e920eca
  if [ ! -f "$controllerArchive" ]; then
    curl --fail --location --retry 3 'https://github.com/Sikarugir-App/Template/releases/download/v1.0/Template-1.0.30.tar.xz' -o "$controllerArchive.part"
    mv "$controllerArchive.part" "$controllerArchive"
  fi
  [ "$(shasum -a 256 "$controllerArchive" | cut -d' ' -f1)" = "$controllerSHA" ] || { echo 'Controller runtime checksum mismatch' >&2; exit 1; }
  controllerExtract="$(mktemp -d "$controllerCache/extracted.XXXXXX")"
  tar -xJf "$controllerArchive" -C "$controllerExtract"
  SDL2_LIBRARY_DIR="$(find "$controllerExtract" -type d -name Frameworks -print -quit)"
  [ -n "$SDL2_LIBRARY_DIR" ] || { echo 'Controller runtime Frameworks missing' >&2; exit 1; }
  export SDL2_LIBRARY_DIR
fi
if [ -z "${SDL2_CFLAGS:-}" ]; then
  brew list sdl2 >/dev/null 2>&1 || brew install sdl2
  export SDL2_CFLAGS="-I$(brew --prefix sdl2)/include/SDL2"
fi
bash Engine/controller-hid/build.sh
