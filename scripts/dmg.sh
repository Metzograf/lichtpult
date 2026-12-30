#!/bin/zsh
# Packs an app into a disk image: scripts/dmg.sh <app> <dmg>
# NOTARIZED=1 leaves out the instructions for the first start, because macOS then opens the app without them.
# Needs dmgbuild: pip install --require-hashes -r scripts/requirements.txt
set -e
APP=${1:?app}; DMG=${2:?dmg}; APP=${APP:A}; DMG=${DMG:A}
cd "${0:A:h}/.."
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
swift scripts/dmg-background.swift "$TMP" ${NOTARIZED:+plain}
tiffutil -cathidpicheck "$TMP/background.png" "$TMP/background@2x.png" -out "$TMP/background.tiff" >/dev/null 2>&1
mkdir -p "${DMG:h}"; rm -f "$DMG"
${DMGBUILD:-dmgbuild} -s scripts/dmg-settings.py -D app="$APP" -D background="$TMP/background.tiff" -D plain="${NOTARIZED:-}" Lichtpult "$DMG"
hdiutil verify -quiet "$DMG"
echo "Packed $DMG"
