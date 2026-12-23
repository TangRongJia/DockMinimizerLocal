#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" != "--live" ]]; then
    echo "This opt-in test moves the pointer and clicks a temporary app's Dock icon."
    echo "Start DockMinimizer Local in Hide mode, then run $0 --live in a graphical session."
    exit 2
fi
mkdir -p .build
work=$(mktemp -d "$PWD/.build/live.XXXXXXXX")
fixture=""
cleanup() {
    if [[ -n "$fixture" ]]; then
        kill "$fixture" 2>/dev/null || true
        wait "$fixture" 2>/dev/null || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT
app="$work/DockFixture.app"
mkdir -p "$app/Contents/MacOS"
cp Tests/Live/Info.plist "$app/Contents/"
xcrun clang -fobjc-arc -framework Cocoa Tests/Live/Fixture.m -o "$app/Contents/MacOS/DockFixture"
codesign -fs - "$app"
xcrun clang -fobjc-arc -framework Cocoa -framework ApplicationServices Tests/Live/Check.m -o "$work/check"
"$app/Contents/MacOS/DockFixture" &
fixture=$!
"$work/check" "$fixture" "$app"
