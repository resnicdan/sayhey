#!/bin/bash
# Builds the menu-bar app into build/ and signs it with the sandbox entitlements.
# Signs ad-hoc unless SIGN_IDENTITY names a signing identity. --install copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

# Rename the app here; nothing else needs to change.
APP_NAME="SayHey"
BUNDLE_ID="io.github.resnicdan.sayhey"
VERSION="0.1.0"
BUILD_NUMBER="1"
COPYRIGHT_HOLDER="Dan Resnic"
COPYRIGHT_YEAR="2026"

PRODUCT="TriggerApp"
APP="build/$APP_NAME.app"
USAGE="usage: ./build.sh [--install]   (set SIGN_IDENTITY to sign with your own identity)"

install=false
for arg in "$@"; do
  case "$arg" in
    --install) install=true ;;
    -h|--help) echo "$USAGE"; exit 0 ;;
    *) echo "$USAGE" >&2; exit 2 ;;
  esac
done

swift build -c release --product "$PRODUCT"
BIN_DIR="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$PRODUCT" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sed -e "s|__APP_NAME__|$APP_NAME|g" \
    -e "s|__BUNDLE_ID__|$BUNDLE_ID|g" \
    -e "s|__VERSION__|$VERSION|g" \
    -e "s|__BUILD__|$BUILD_NUMBER|g" \
    -e "s|__COPYRIGHT__|Copyright © $COPYRIGHT_YEAR $COPYRIGHT_HOLDER. MIT License.|g" \
    Resources/Info.plist.template > "$APP/Contents/Info.plist"
plutil -lint -s "$APP/Contents/Info.plist"

# Only an explicitly set SIGN_IDENTITY is used; the keychain is never searched for one.
identity="${SIGN_IDENTITY:-}"
sign_args=(--force --entitlements Resources/App.entitlements)
if [[ -z "$identity" || "$identity" == "-" ]]; then
  sign_args+=(--sign -)
  echo "warning: signing ad-hoc. macOS forgets the app's permissions every time you rebuild." >&2
  echo "warning: to keep them, sign with your own identity:" >&2
  echo "warning:   security find-identity -v -p codesigning" >&2
  echo "warning:   SIGN_IDENTITY=\"Apple Development: Your Name (TEAMID)\" ./build.sh" >&2
else
  sign_args+=(--sign "$identity" --options runtime)
  # Developer ID signatures need a secure timestamp for notarization.
  identity_line="$(security find-identity -v -p codesigning 2>/dev/null | grep -F -- "$identity" || true)"
  if [[ "$identity" == *"Developer ID Application"* || "$identity_line" == *"Developer ID Application"* ]]; then
    sign_args+=(--timestamp)
  fi
fi
codesign "${sign_args[@]}" "$APP"
echo "Built $APP"

if $install; then
  pkill -x "$APP_NAME" 2>/dev/null || true
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/$APP_NAME.app"
  ditto "$APP" "$HOME/Applications/$APP_NAME.app"
  echo "Installed to ~/Applications/$APP_NAME.app"
fi
