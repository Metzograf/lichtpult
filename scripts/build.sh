#!/bin/zsh
# Builds and signs build/Lichtpult.app.
#
#   OUT=path        write the app to a different place
#   VERSION=1.2.3   set the version, otherwise it comes from the latest git tag
#   SIGN_ID=name    use this signing identity, "-" makes an ad-hoc signature
#   TESTBED=1       build the test version in build/testbed instead (see CONTRIBUTING.md)
set -e
cd "${0:A:h}/.."

if [[ -n "$TESTBED" ]]; then
  FLAGS=(--scratch-path .build/testbed -Xswiftc -DTESTBED); BIN=.build/testbed/release; SUFFIX=.testbed; APP=${OUT:-build/testbed/Lichtpult.app}
else
  FLAGS=(); BIN=.build/release; SUFFIX=; APP=${OUT:-build/Lichtpult.app}
fi
[[ "$APP" == *.app ]] || { echo "OUT must end in .app"; exit 1; }
VERSION=${VERSION:-$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || echo 0.0.0)}; VERSION=${VERSION#v}
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+(\.[0-9]+)?$' ]] || { echo "Not a version: $VERSION"; exit 1; }
BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)

swift build -c release --product Lichtpult $FLAGS
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp $BIN/Lichtpult "$APP/Contents/MacOS/"

# Lichtpult.icon is the drawing without a border, macOS cuts it to shape. With only an icns file, macOS shows a gray tile at small sizes.
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
xcrun actool Icon/Lichtpult.icon --compile "$TMP" --app-icon Lichtpult --platform macosx --target-device mac --minimum-deployment-target 26.0 --output-partial-info-plist "$TMP/p.plist" --errors >/dev/null
cp "$TMP/Assets.car" "$APP/Contents/Resources/"
iconutil -c icns Icon/Lichtpult.iconset -o "$APP/Contents/Resources/Lichtpult.icns"
for F in Languages/*.xcstrings; do xcrun xcstringstool compile "$F" --output-directory "$APP/Contents/Resources"; done
cp LICENSE THIRD_PARTY.md "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>de.metzograf.lichtpult$SUFFIX</string>
<key>CFBundleName</key><string>Lichtpult</string>
<key>CFBundleExecutable</key><string>Lichtpult</string>
<key>CFBundleIconFile</key><string>Lichtpult</string>
<key>CFBundleIconName</key><string>Lichtpult</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>de</string><string>es</string><string>fr</string><string>uk</string><string>ru</string><string>zh-Hans</string><string>hi</string><string>ja</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPhotoLibraryUsageDescription</key><string>Lichtpult reads your photos on this Mac to find blurred, black and duplicate shots. Only what you explicitly confirm is deleted.</string>
</dict></plist>
P

# With a certificate, macOS remembers the access to Photos across builds. Without one, it asks again after each build.
SIGN_ID=${SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/{print $2; exit}')}
SIGN=(--force --options runtime --entitlements scripts/Lichtpult.entitlements --sign "${SIGN_ID:--}")
[[ "$SIGN_ID" == "Developer ID"* ]] && SIGN+=(--timestamp)
codesign $SIGN "$APP"
codesign --verify --strict "$APP"
echo "Built $APP, version $VERSION ($BUILD)"
