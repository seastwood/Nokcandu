#!/bin/bash
# Writes the Homebrew cask for a Nokcandu release to standard output.
# Usage: packaging/homebrew/render-cask.sh <version> <dmg sha256>
set -euo pipefail
version="${1:?version}"; sha="${2:?sha256}"
[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { echo "Not a release version: $version" >&2; exit 1; }
[[ "$sha" =~ ^[0-9a-f]{64}$ ]] || { echo "Not a SHA-256: $sha" >&2; exit 1; }
sed -e "s/@VERSION@/$version/" -e "s/@SHA256@/$sha/" "$(dirname "$0")/nokcandu.rb.in"
