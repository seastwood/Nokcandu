#!/bin/bash
# The release gate: run before tagging a release. It refuses (exit 1) unless every check passes:
#   VERSION and its release notes, a clean tree that's pushed to origin/main, no existing tag for this version
#   elsewhere, every unit test, the build-script tests, a release build, and the screen check (UI check).
# On success it prints the commands to tag and push the release (it never tags or pushes itself).
#   Tools/release/release-check.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
FAILED=()
step() { printf '\n== %s\n' "$1"; }
fail() { echo "FAIL: $1"; FAILED+=("$1"); }

step "Version and release notes"
V="$(tr -d '[:space:]' < VERSION 2>/dev/null)"
if [ -z "$V" ]; then fail "VERSION is empty"; else echo "VERSION $V"; fi
NOTES="release-notes/v$V.md"
if [ ! -s "$NOTES" ]; then fail "$NOTES is missing or empty"; else echo "$NOTES ($(wc -l < "$NOTES" | tr -d ' ') lines)"; fi

step "Git"
git fetch -q origin 2>/dev/null || fail "couldn't fetch origin"
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then fail "uncommitted changes"; git status --short --untracked-files=no | head; fi
# Untracked files under these paths build locally but are missing from the tagged commit, so CI fails.
UNTRACKED_SRC="$(git ls-files --others --exclude-standard -- Sources Tests Package.swift Resources .github Tools build-app.sh make-dmg.sh)"
if [ -n "$UNTRACKED_SRC" ]; then fail "untracked source files (add or remove them)"; echo "$UNTRACKED_SRC" | head; fi
HEAD="$(git rev-parse HEAD)"
if [ "$HEAD" != "$(git rev-parse origin/main 2>/dev/null)" ]; then fail "HEAD isn't origin/main (push first, or check out main)"; else echo "HEAD is origin/main ($(git rev-parse --short HEAD))"; fi
REMOTE_TAG="$(git ls-remote --tags origin "refs/tags/v$V" 2>/dev/null | cut -f1)"
if [ -n "$REMOTE_TAG" ] && [ "$REMOTE_TAG" != "$HEAD" ]; then fail "tag v$V already exists on origin at another commit (${REMOTE_TAG:0:7})"; fi

step "Unit tests"
swift test >/tmp/nokcandu-release-tests.log 2>&1
RC=$?
grep -E "Executed [0-9]+ tests" /tmp/nokcandu-release-tests.log | tail -1
[ "$RC" = 0 ] || fail "unit tests failed (exit $RC; see /tmp/nokcandu-release-tests.log)"

step "Build-script tests"
python3 -m unittest discover -s Tests/BuildScripts 2>&1 | tail -3
[ "${PIPESTATUS[0]}" = 0 ] || fail "build-script tests failed"

step "Release build and screen check"
if swift build -c release --product Nokcandu >/tmp/nokcandu-release-build.log 2>&1 && swift build -c release --product NokcanduStreams >>/tmp/nokcandu-release-build.log 2>&1; then
  BIN="$(swift build -c release --show-bin-path)"
  if /usr/bin/perl -e "alarm 180; exec @ARGV" "$BIN/Nokcandu" --ui-check /tmp/nokcandu-ui-check.log; then tail -1 /tmp/nokcandu-ui-check.log
  else cat /tmp/nokcandu-ui-check.log 2>/dev/null; fail "screen check failed"; fi
else
  tail -20 /tmp/nokcandu-release-build.log; fail "release build failed"
fi

echo
if [ ${#FAILED[@]} -gt 0 ]; then
  echo "NOT READY to release v$V:"; for f in "${FAILED[@]}"; do echo "  - $f"; done
  exit 1
fi
echo "READY to release v$V. To publish it:"
echo "  git tag v$V && git push origin v$V"
