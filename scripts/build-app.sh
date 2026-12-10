#!/bin/bash
# Compila NextMeeting y genera build/NextMeeting.app
# Uso: ./scripts/build-app.sh [--install]   (--install la copia a /Applications)
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/NextMeeting.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/NextMeeting "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
codesign --force --sign - "$APP" >/dev/null

echo "✅ $APP"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x NextMeeting 2>/dev/null || true
    rm -rf /Applications/NextMeeting.app
    cp -R "$APP" /Applications/
    open /Applications/NextMeeting.app
    echo "✅ Instalada en /Applications y abierta"
fi
