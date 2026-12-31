#!/bin/bash
# Builds "Notebook & Dynare Quick Look.app" (host app + Quick Look preview extension) without an Xcode project.
#   ./build.sh            build into ./build
#   ./build.sh install    build, copy to /Applications (or $INSTALL_DIR), register the extension
#   ./build.sh dist       build and zip the app into ./build for a GitHub release
set -euo pipefail
cd "$(dirname "$0")"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
[ -d "$DEVELOPER_DIR" ] || export DEVELOPER_DIR=/Library/Developer/CommandLineTools
SDK=$(xcrun --sdk macosx --show-sdk-path)
MIN=12.0
APP_NAME="Notebook & Dynare Quick Look"
BUILD=build
APP="$BUILD/$APP_NAME.app"
APPEX="$APP/Contents/PlugIns/NotebookModPreview.appex"

rm -rf "$BUILD"; mkdir -p "$BUILD"; touch "$BUILD/.metadata_never_index"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"

compile() { # out, extra flags..., sources...
  local out=$1; shift
  local slices=()
  for arch in arm64 x86_64; do
    xcrun swiftc -sdk "$SDK" -target "$arch-apple-macos$MIN" -O -swift-version 5 "$@" -o "$out.$arch"
    slices+=("$out.$arch")
  done
  lipo -create "${slices[@]}" -output "$out"; rm -f "${slices[@]}"
}

echo "• compiling extension"
compile "$APPEX/Contents/MacOS/NotebookModPreview" \
  -application-extension -parse-as-library -module-name NotebookModPreview ${EXTRA_SWIFT_FLAGS:-} \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -framework Cocoa -framework Quartz -framework WebKit \
  Sources/Shared/PageBuilder.swift Sources/Shared/BinaryFormats.swift Sources/Extension/PreviewViewController.swift

echo "• compiling host app"
compile "$APP/Contents/MacOS/NotebookModQuickLook" -module-name NotebookModQuickLook \
  -framework Cocoa Sources/HostApp/main.swift

echo "• compiling render-page test tool"
xcrun swiftc -sdk "$SDK" -O -module-name RenderPage -o "$BUILD/render-page" \
  Sources/Shared/PageBuilder.swift Sources/Shared/BinaryFormats.swift Sources/RenderCLI/main.swift

echo "• resources"
cp Support/HostApp-Info.plist "$APP/Contents/Info.plist"
cp Support/Extension-Info.plist "$APPEX/Contents/Info.plist"
cp Resources/*.js Resources/hl-*.css Resources/viewer.css "$APPEX/Contents/Resources/"
python3 -I tools/inline_katex_css.py Resources "$APPEX/Contents/Resources/katex.inline.css"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "• signing (ad-hoc)"
codesign --force --sign - --timestamp=none --options runtime \
  --entitlements Support/Extension.entitlements "$APPEX"
codesign --force --sign - --timestamp=none --options runtime \
  --entitlements Support/HostApp.entitlements "$APP"
codesign --verify --strict --verbose=1 "$APP"

# The build copy carries the same extension ID as the installed app. If Launch Services/pluginkit
# notice it, replacing or deleting it later makes pluginkit drop the extension entirely, so we
# unregister it and remove it once it has been zipped or installed.
forget_build_copy() {
  pluginkit -r "$APPEX" 2>/dev/null || true
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$APP" 2>/dev/null || true
  rm -rf "$APP"
}

if [ "${1:-}" = "dist" ]; then
  (cd "$BUILD" && ditto -c -k --keepParent "$APP_NAME.app" NotebookDynareQuickLook.zip)
  echo "• $BUILD/NotebookDynareQuickLook.zip"
  forget_build_copy
fi

if [ "${1:-}" = "install" ]; then
  DEST="${INSTALL_DIR:-/Applications}/$APP_NAME.app"
  echo "• installing to $DEST"
  pluginkit -r "$DEST/Contents/PlugIns/NotebookModPreview.appex" 2>/dev/null || true
  rm -rf "$DEST"; ditto "$APP" "$DEST"
  forget_build_copy
  LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$LSREG" -f -R "$DEST"
  # pkd sometimes drops a freshly replaced extension; register until it sticks.
  for _ in 1 2 3 4 5; do
    pluginkit -a "$DEST/Contents/PlugIns/NotebookModPreview.appex"; sleep 2
    pluginkit -e use -i io.github.thanhqtran.NotebookModQuickLook.Preview
    pluginkit -m -i io.github.thanhqtran.NotebookModQuickLook.Preview | grep -q '^+' && break
  done
  pluginkit -m -i io.github.thanhqtran.NotebookModQuickLook.Preview
  qlmanage -r >/dev/null 2>&1; qlmanage -r cache >/dev/null 2>&1
  # Restart the Quick Look UI service so it drops cached extensions. It ignores SIGTERM, and killall
  # cannot match it (process names are truncated to 16 chars). launchd restarts it on demand.
  pkill -KILL -f QuickLookUIService.xpc 2>/dev/null || true
  echo "Installed. Select a .ipynb or .mod file in Finder and press Space."
fi
