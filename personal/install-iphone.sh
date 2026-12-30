#!/bin/bash
# Sign the app built on GitHub with your free Apple ID and put it on your iPhone.
#
#   bash install-iphone.sh ~/Downloads/StrokesGained-unsigned.zip   first time, or a new build
#   bash install-iphone.sh                                       weekly renewal
#
# Needs once: Xcode signed in to your Apple ID, and the small "OGA Signer" app
# from the setup steps run on the phone. That is what gives this Mac a
# certificate and a 7-day profile. Only Apple's own tools are used. Installing
# over the old copy keeps the app's data; never delete the app to renew it.
set -euo pipefail

BUNDLE_ID="com.jgaleach.ogascratch"
HOME_DIR="$(cd "$(dirname "$0")" && pwd)"   # everything lives beside this script
SIGNER="${OGA_SIGNER:-$HOME_DIR/OGASigner/OGASigner.xcodeproj}"
IPA="$HOME_DIR/OGAScratch-unsigned.ipa"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
stop() { echo; echo "STOPPED: $*" >&2; exit 1; }

mkdir -p "$HOME_DIR"
xcodebuild -version >/dev/null 2>&1 || stop "Xcode isn't ready. Open it once, then run: sudo xcode-select -s /Applications/Xcode.app"
[ -d "$SIGNER" ] || stop "Can't find the signer project at $SIGNER"

# 1. The build: a .zip from GitHub, a bare .ipa, or the one kept from last time.
if [ $# -ge 1 ]; then
  [ -e "$1" ] || stop "No file at $1"
  case "$1" in
    *.zip) unzip -qo "$1" -d "$WORK/zip"; found="$(find "$WORK/zip" -name '*.ipa' | head -1)"
           [ -n "$found" ] || stop "No .ipa inside $1"; cp "$found" "$IPA" ;;
    *.ipa) [ "$1" -ef "$IPA" ] || cp "$1" "$IPA" ;;
    *) stop "Expected a .zip or .ipa" ;;
  esac
fi
[ -f "$IPA" ] || stop "No build yet. Give the file you downloaded from GitHub."

# 2. Ask Xcode for a fresh profile by rebuilding the signer app.
echo "1/4  Getting a fresh 7-day profile from Apple…"
xcodebuild -project "$SIGNER" -scheme OGASigner -configuration Debug -destination 'generic/platform=iOS' \
  -derivedDataPath "$WORK/signer" -allowProvisioningUpdates build >"$WORK/signer.log" 2>&1 \
  || { grep -E "error:" "$WORK/signer.log" | sort -u | head -5; stop "Xcode couldn't sign. Open the OGASigner project, press Run with the iPhone connected, then try again."; }
SIGNED="$(find "$WORK/signer/Build/Products" -maxdepth 2 -name '*.app' -type d | head -1)"
PROFILE="$SIGNED/embedded.mobileprovision"
[ -f "$PROFILE" ] || stop "Xcode made no profile. Check the signer's Team is your Personal Team."
security cms -D -i "$PROFILE" >"$WORK/profile.plist" 2>/dev/null
pb() { /usr/libexec/PlistBuddy -c "Print :$1" "$WORK/profile.plist"; }
TEAM="$(pb TeamIdentifier:0)"
[ "$(pb Entitlements:application-identifier)" = "$TEAM.$BUNDLE_ID" ] || stop "The signer's Bundle Identifier must be exactly $BUNDLE_ID"
/usr/libexec/PlistBuddy -x -c "Print :Entitlements" "$WORK/profile.plist" >"$WORK/entitlements.plist"
# The certificate the signer app was signed with, by fingerprint.
(cd "$WORK" && codesign -d --extract-certificates "$SIGNED" >/dev/null 2>&1)
IDENTITY="$(openssl x509 -inform DER -in "$WORK/codesign0" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
[ -n "$IDENTITY" ] || stop "Couldn't read your signing certificate."

# 3. Sign the real app, inside out.
echo "2/4  Signing Strokes Gained…"
unzip -qo "$IPA" -d "$WORK/app"
APP="$(find "$WORK/app/Payload" -maxdepth 1 -name '*.app' -type d | head -1)"
[ -n "$APP" ] || stop "The build has no app in it."
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Info.plist"
cp "$PROFILE" "$APP/embedded.mobileprovision"
xattr -cr "$APP"
if [ -d "$APP/Frameworks" ]; then
  find "$APP/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -print0 |
    while IFS= read -r -d '' f; do codesign -f -s "$IDENTITY" --timestamp=none "$f" 2>/dev/null; done
fi
codesign -f -s "$IDENTITY" --timestamp=none --entitlements "$WORK/entitlements.plist" "$APP" 2>/dev/null \
  || stop "Signing failed. If macOS asked for your keychain password, run this again and choose Always Allow."
codesign --verify --deep --strict "$APP" || stop "The signature didn't check out."

# 4. Install.
echo "3/4  Looking for your iPhone…"
xcrun devicectl list devices --json-output "$WORK/devices.json" >"$WORK/devices.txt" 2>/dev/null || true
# Real iPhones only: newer Xcodes list simulated ones too.
# (Written to a file first: the bash that comes with macOS can't read it inside "$(…)".)
cat > "$WORK/find.py" <<'P'
import json, re, sys
try: ds = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: ds = []
ids = [d["identifier"] for d in ds if d.get("hardwareProperties", {}).get("deviceType") == "iPhone"
       and d.get("hardwareProperties", {}).get("reality", "physical") == "physical"
       and d.get("connectionProperties", {}).get("pairingState") == "paired"]
if len(ids) != 1:  # the printed table, in case the file's layout has changed
    rows = [l for l in open(sys.argv[2]) if "iPhone" in l and "simulated" not in l and "unavailable" not in l]
    ids = [m[0] for m in (re.findall(r"[0-9A-F]{8}-(?:[0-9A-F]{16}|[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12})", l) for l in rows) if m]
if len(ids) == 1: print(ids[0])
P
DEVICE="${OGA_DEVICE:-}"
[ -n "$DEVICE" ] || DEVICE="$(python3 "$WORK/find.py" "$WORK/devices.json" "$WORK/devices.txt")"
[ -n "$DEVICE" ] || { xcrun devicectl list devices || true; stop "Connect and unlock your iPhone. If more than one is listed, run: OGA_DEVICE=<identifier> bash $0"; }
echo "4/4  Installing…"
xcrun devicectl device install app --device "$DEVICE" "$APP" >"$WORK/install.log" 2>&1 \
  || { tail -8 "$WORK/install.log"; stop "The install failed. Unlock the phone, check the cable, and try again."; }

echo
echo "Done. Strokes Gained is on your iPhone and opens until: $(pb ExpirationDate)"
echo "Run this again before then to renew it:  bash $0"
