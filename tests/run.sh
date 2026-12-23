#!/usr/bin/env bash
# Unit tests for feedback_ui: the backend's response-state mapping (C++, Qt Core only) and the
# view's wording (node). Builds into $TMPDIR. Without Qt 6 pkg-config files on PATH it runs itself
# in a nix shell.
set -eu
cd "$(dirname "$0")/.."
if ! pkg-config --exists Qt6Core 2>/dev/null || ! command -v node >/dev/null; then
    exec nix shell nixpkgs#qt6.qtbase nixpkgs#pkg-config nixpkgs#gcc nixpkgs#nodejs --command "$0" "$@"
fi
out=${TMPDIR:-/tmp}/feedback_ui_tests
mkdir -p "$out"
c++ -std=c++17 -Wall -Wextra -Werror -fPIC -Isrc tests/response_state_test.cpp src/ResponseState.cpp \
    $(pkg-config --cflags --libs Qt6Core) -o "$out/response_state_test"
rc=0
echo "== response_state_test"; "$out/response_state_test" || rc=1
echo "== copy.test.mjs"; node --test tests/ || rc=1
exit $rc
