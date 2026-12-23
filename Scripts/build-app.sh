#!/bin/bash
# Builds Lumen.app from the release binary. Pass --install to copy it to
# /Applications (recommended -- gives "Start at login" a stable path to register).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="Lumen.app"
SPARKLE="${APP}/Contents/Frameworks/Sparkle.framework"

# Ad-hoc signature, so SMAppService (login item) and Launch Services accept the bundle.
sign() { codesign --force --sign - "$@"; }

echo "Building release binary..."
swift build -c release
BIN="$(swift build -c release --show-bin-path)"

echo "Assembling ${APP} ..."
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources" "${APP}/Contents/Frameworks"
cp "${BIN}/Lumen"          "${APP}/Contents/MacOS/Lumen"
cp "bundle/Info.plist"     "${APP}/Contents/Info.plist"
cp "bundle/AppIcon.icns"   "${APP}/Contents/Resources/AppIcon.icns"
ditto "${BIN}/Sparkle.framework" "${SPARKLE}"
# Both licenses ask to be included in every copy.
cp "LICENSE"                                     "${APP}/Contents/Resources/LICENSE"
cp ".build/artifacts/sparkle/Sparkle/LICENSE"    "${APP}/Contents/Resources/Sparkle-LICENSE"

# The XPC services are for sandboxed apps only (Sparkle's sandboxing guide).
rm -rf "${SPARKLE}/XPCServices" "${SPARKLE}/Versions/B/XPCServices"

# Inside out: a signature covers what is already signed within.
sign "${SPARKLE}/Versions/B/Autoupdate"
sign "${SPARKLE}/Versions/B/Updater.app"
sign "${SPARKLE}"
sign "${APP}"
codesign --verify --deep --strict "${APP}"

echo "Built ./${APP}"

if [[ "${1:-}" == "--install" ]]; then
    DEST="/Applications/${APP}"
    # Quit a running copy so we can overwrite it.
    pkill -f "/Applications/Lumen.app/Contents/MacOS/Lumen" 2>/dev/null || true
    rm -rf "${DEST}"
    ditto "${APP}" "${DEST}"
    echo "Installed to ${DEST}"
    echo "Launch it (open ${DEST}), then tick 'Start at login' in the menu."
else
    echo "Tip: re-run with --install to copy it to /Applications (recommended for login-at-start)."
fi
