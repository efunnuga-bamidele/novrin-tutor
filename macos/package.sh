#!/bin/bash
# Builds dist/: the app and a disk image. The family's script does the work; this one takes everything private out of it
# and checks the promise that the app cannot send anything.
set -euo pipefail
cd "$(dirname "$0")"
# shellcheck disable=SC1091
source ./app.env
../../novrin-kit/scripts/package-app.sh "$PWD" --app-only >/dev/null
app="dist/$NAME.app"
program="$app/Contents/MacOS/$EXECUTABLE"
/usr/libexec/PlistBuddy -c "Set :NSHumanReadableCopyright Copyright © 2026 Novrin. MIT licence." "$app/Contents/Info.plist"
# The compiler leaves the folders of this computer in the program, and with them the user's name
strip -S "$program"
if LC_ALL=C grep -raqiF -e "$HOME" -e "$(id -un)" -e "/Users/" "$app"; then echo "A path or user name of this computer is still in the app." >&2; exit 1; fi
used=$(nm -u "$program"; otool -L "$program")
grep -q SystemLanguageModel <<<"$used" || { echo "The check for network code does not see what the program uses." >&2; exit 1; }
if grep -iE 'PrivateCloud|AsyncImage|URLSession|URLRequest|URLConnection|CFNetwork|CFSocket|CFStream|CFHTTP|_nw_|Network\.framework|WebKit|_connect$|_socket$|_getaddrinfo$' <<<"$used"; then echo "The program contains network code." >&2; exit 1; fi
# Apple's model is only there from macOS 26 on; before that the app must start without it
grep 'FoundationModels.framework' <<<"$used" | grep -q 'weak' || { echo "The app would not start on macOS 14: FoundationModels is not weak." >&2; exit 1; }
# It must never become the standard app for a kind of file by itself
if /usr/libexec/PlistBuddy -c "Print :CFBundleDocumentTypes" "$app/Contents/Info.plist" >/dev/null 2>&1; then echo "The app declares document types." >&2; exit 1; fi
codesign --force --sign - --options runtime "$app"
codesign --verify --strict "$app"
work=$(mktemp -d "${TMPDIR:-/tmp}/novrin-package.XXXXXX")
trap 'rm -r "$work"' EXIT
ditto "$app" "$work/$NAME.app"
ln -s /Applications "$work/Applications"
hdiutil create -quiet -ov -volname "$NAME" -srcfolder "$work" -format UDZO "dist/$SLUG-$(cat VERSION)-$(uname -m).dmg"
ls -d "$PWD"/dist/*
