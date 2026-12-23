#!/usr/bin/env bash
# Unit tests for feedback_ui: the backend's response-state mapping (C++, Qt Core only) and the
# view's wording (node), and the view itself against a stand-in backend (qmltestrunner, offscreen,
# with the design system Basecamp 0.4.2 ships). Builds into $TMPDIR. Without Qt 6 pkg-config files on PATH it runs itself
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
# The design system as Basecamp 0.4.2 ships it (its Logos.Controls / Logos.Theme are plain QML).
ds_rev=e43a4817b0febc508ce1c044dd424c08598036a8
ds=$(nix flake prefetch --json "github:logos-co/logos-design-system/$ds_rev" | node -e 'process.stdin.on("data",d=>console.log(JSON.parse(d).storePath))')
qtbase=$(nix build --no-link --print-out-paths nixpkgs#qt6.qtbase)
qtdecl=$(nix build --no-link --print-out-paths nixpkgs#qt6.qtdeclarative)
echo "== tests/qml"
env -u LD_LIBRARY_PATH QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
    QT_PLUGIN_PATH="$qtbase/lib/qt-6/plugins" QML_IMPORT_PATH="$ds/src/qml:$qtdecl/lib/qt-6/qml" \
    "$qtdecl/bin/qmltestrunner" -input tests/qml || rc=1
exit $rc
