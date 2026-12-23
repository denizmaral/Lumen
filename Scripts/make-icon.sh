#!/bin/bash
# Renders the app icon and packs it into bundle/AppIcon.icns.
set -euo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

swift Scripts/make-icon.swift "${TMP}/icon-1024.png"

ICONSET="${TMP}/Lumen.iconset"
mkdir -p "${ICONSET}"
for s in 16 32 128 256 512; do
    d=$((s * 2))
    sips -z "${s}" "${s}" "${TMP}/icon-1024.png" --out "${ICONSET}/icon_${s}x${s}.png"     >/dev/null
    sips -z "${d}" "${d}" "${TMP}/icon-1024.png" --out "${ICONSET}/icon_${s}x${s}@2x.png" >/dev/null
done

mkdir -p bundle
iconutil -c icns "${ICONSET}" -o bundle/AppIcon.icns
echo "wrote bundle/AppIcon.icns"
