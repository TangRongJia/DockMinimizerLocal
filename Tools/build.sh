#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/ModuleCache dist
work=$(mktemp -d "$PWD/.build/stage.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
name="DockMinimizer Local.app"
app="$work/$name"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
plutil -lint Resources/Info.plist
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns NOTICE.txt "$app/Contents/Resources/"
for arch in arm64 x86_64; do
    echo "Building $arch"
    xcrun swiftc -swift-version 6 -O -whole-module-optimization -module-cache-path "$PWD/.build/ModuleCache" \
        -target "$arch-apple-macos15.0" -module-name DockMinimizerLocal Sources/*.swift -o "$work/$arch"
done
exe="$app/Contents/MacOS/DockMinimizerLocal"
lipo -create "$work/arm64" "$work/x86_64" -output "$exe"
lipo "$exe" -verify_arch arm64 x86_64
codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime "$app"
codesign --verify --strict --all-architectures --verbose=2 "$app"
ditto -c -k --keepParent --norsrc "$app" "$work/DockMinimizerLocal.zip"
if [[ -e "dist/$name" ]]; then mv "dist/$name" "$work/previous.app"; fi
mv "$app" "dist/$name"
mv "$work/DockMinimizerLocal.zip" dist/
(cd dist && shasum -a 256 DockMinimizerLocal.zip > SHA256SUMS)
echo "Ready: $PWD/dist/$name"
