#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")" && pwd)"
PRIMARY_APP="$ROOT/TCMS.app"
LEGACY_APP="$ROOT/TCMSMacClient.app"
SRC="$ROOT/AppKitClient/main.m"
EXECUTABLE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$ROOT/AppKitClient/Info.plist")"

build_app() {
    app="$1"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    rm -f "$app/Contents/MacOS"/*
    cp "$ROOT/AppKitClient/Info.plist" "$app/Contents/Info.plist"
    /usr/bin/clang -fobjc-arc -mmacosx-version-min=12.0 -framework Cocoa -framework AVKit -framework AVFoundation "$SRC" -o "$app/Contents/MacOS/$EXECUTABLE"
    printf 'APPL????' > "$app/Contents/PkgInfo"
}

build_app "$PRIMARY_APP"

if [ -d "$LEGACY_APP" ]; then
    build_app "$LEGACY_APP"
    echo "Updated legacy bundle $LEGACY_APP"
fi

echo "Built $PRIMARY_APP"
