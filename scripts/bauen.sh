#!/bin/zsh
# Baut build/Lichtpult.app und signiert sie, damit macOS die Fotos-Freigabe über Neubauten hinweg behält.
# Mit PRUEFSTAND=1 entsteht stattdessen build/pruefstand/Lichtpult.app mit Testordner und Selbsttest.
set -e
cd "${0:A:h}/.."
if [[ -n "$PRUEFSTAND" ]]; then
  FLAGS=(--scratch-path .build/pruefstand -Xswiftc -DPRUEFSTAND); BIN=.build/pruefstand/release; KENNUNG=.pruefstand; APP=build/pruefstand/Lichtpult.app
else
  FLAGS=(); BIN=.build/release; APP=${ZIEL:-build/Lichtpult.app}
fi
swift build -c release --product Lichtpult $FLAGS
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp $BIN/Lichtpult "$APP/Contents/MacOS/"
# Lichtpult.icon ist die randlose Zeichnung, macOS schneidet sie selbst zu. Aus einer icns allein macht es bei kleinen Größen eine graue Kachel.
SYMBOL=$(mktemp -d)
xcrun actool Symbol/Lichtpult.icon --compile "$SYMBOL" --app-icon Lichtpult --platform macosx --target-device mac --minimum-deployment-target 26.0 --output-partial-info-plist "$SYMBOL/p.plist" --errors >/dev/null
cp "$SYMBOL/Assets.car" "$APP/Contents/Resources/"; rm -rf "$SYMBOL"
# Übersetzungen: Englisch ist Standard, sonst gilt die Sprache des Macs.
for K in Languages/*.xcstrings; do xcrun xcstringstool compile "$K" --output-directory "$APP/Contents/Resources"; done
iconutil -c icns Symbol/Lichtpult.iconset -o "$APP/Contents/Resources/Lichtpult.icns"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>de.metzograf.lichtpult$KENNUNG</string>
<key>CFBundleName</key><string>Lichtpult</string>
<key>CFBundleExecutable</key><string>Lichtpult</string>
<key>CFBundleIconFile</key><string>Lichtpult</string>
<key>CFBundleIconName</key><string>Lichtpult</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.13</string>
<key>CFBundleVersion</key><string>14</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>de</string><string>es</string><string>fr</string><string>uk</string><string>ru</string><string>zh-Hans</string><string>hi</string><string>ja</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPhotoLibraryUsageDescription</key><string>Lichtpult reads your photos on this Mac to find blurred, black and duplicate shots. Only what you explicitly confirm is deleted.</string>
</dict></plist>
P
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --options runtime --entitlements scripts/Lichtpult.entitlements --sign "${ID:--}" "$APP"
codesign --verify "$APP" && echo "Fertig: $PWD/$APP"
