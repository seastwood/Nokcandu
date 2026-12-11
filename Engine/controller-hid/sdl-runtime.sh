#!/bin/bash
# Sikarugir's original Wine 11 bus uses its versioned SDL2 compatibility runtime, libSDL2-2.0.0.dylib.
# Template 1.0.24 also has an unrelated old libSDL2.dylib beside it: never substitute that, since enumeration and
# backend support differ. Template 1.0.30 ships only the compatibility runtime, with install name libSDL2.dylib and
# libSDL2.dylib a link to it; that layout is accepted, because both names are then the same file.
nokcandu_controller_sdl_runtime() {
    local sdlFolder="$1"
    NOKCANDU_CONTROLLER_SDL_NAME=libSDL2-2.0.0.dylib
    local sdlFile="$sdlFolder/$NOKCANDU_CONTROLLER_SDL_NAME"
    [ -f "$sdlFile" ] || { echo 'The engine SDL2 compatibility runtime is missing; refusing the older fallback.' >&2; return 1; }
    local sdlID
    sdlID="$(/usr/bin/otool -D "$sdlFile" | /usr/bin/tail -1)"
    case "$sdlID" in
        libSDL2-2.0.0.dylib|*/libSDL2-2.0.0.dylib) ;;
        libSDL2.dylib|*/libSDL2.dylib)
            [ -L "$sdlFolder/libSDL2.dylib" ] && [ "$(/bin/realpath "$sdlFolder/libSDL2.dylib")" = "$(/bin/realpath "$sdlFile")" ] || {
                echo 'The SDL2 compatibility runtime is named libSDL2.dylib, but a different libSDL2.dylib is beside it.' >&2; return 1;
            } ;;
        *) echo "The SDL2 compatibility runtime has an unexpected install name ($sdlID)." >&2; return 1 ;;
    esac
    export NOKCANDU_CONTROLLER_SDL_NAME
}
