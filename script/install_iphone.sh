#!/bin/bash
# Baut Nudge für ein iPhone und installiert bzw. aktualisiert die App direkt auf dem Gerät.
set -euo pipefail

NUDGE_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVICE="${NUDGE_DEVICE:?NUDGE_DEVICE muss gesetzt sein}"
BUILD="/private/tmp/Nudge-device-build"
LOG="/private/tmp/Nudge-device-build.log"

cd "$NUDGE_ROOT"
xcodegen generate

echo "Baue Nudge (inkl. Screen Time Extensions)..."
xcodebuild \
  -project Nudge.xcodeproj \
  -scheme Nudge \
  -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$BUILD" \
  -jobs 2 \
  -allowProvisioningUpdates \
  build > "$LOG" 2>&1 || { tail -60 "$LOG"; exit 1; }

echo "Installiere Nudge auf $DEVICE..."
xcrun devicectl device install app \
  --device "$DEVICE" \
  "$BUILD/Build/Products/Debug-iphoneos/Nudge.app"

echo "Fertig! Nudge ist auf $DEVICE installiert."
