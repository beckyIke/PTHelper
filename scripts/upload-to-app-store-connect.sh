#!/bin/bash
# Archives PT Helper (iPhone app plus Watch app) and uploads it to App Store Connect.
# It never submits a build for App Review and never releases one.
#
#   scripts/upload-to-app-store-connect.sh              archive, then upload
#   scripts/upload-to-app-store-connect.sh --no-upload  archive and export an .ipa only
#   scripts/upload-to-app-store-connect.sh --archive "path/to/X.xcarchive"
#                                                       upload an existing archive
#
# Needs an Apple account signed in under Xcode > Settings > Accounts.
# Xcode raises the build number during upload if App Store Connect already has it.
# To start a new version, change Marketing Version in the Xcode project first.
set -euo pipefail

DESTINATION=upload
ARCHIVE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --no-upload) DESTINATION=export ;;
    --archive) ARCHIVE="${2:?--archive needs a path}"; shift ;;
    -h|--help) sed -n '2,13s/^# \{0,1\}//p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

# Resolve a relative --archive path before changing folder.
if [ -n "$ARCHIVE" ]; then
  [ -d "$ARCHIVE" ] || { echo "No archive at: $ARCHIVE" >&2; exit 1; }
  ARCHIVE="$(cd "$ARCHIVE" && pwd)"
fi
cd "$(dirname "$0")/.."

STAMP="$(date +%Y-%m-%d-%H%M%S)"
OUT="${TMPDIR:-/tmp}/PTHelper-upload-$STAMP"
mkdir -p "$OUT"

run() { # run <log name> <command...>
  local log="$OUT/$1.log"; shift
  if ! "$@" >"$log" 2>&1; then
    grep -E "error:|ERROR|\*\* .* FAILED" "$log" | sort -u | head -30 >&2 || true
    echo "Failed. Full log: $log" >&2
    exit 1
  fi
}

if [ -z "$ARCHIVE" ]; then
  echo "Branch $(git branch --show-current), commit $(git rev-parse --short HEAD)"
  if [ -n "$(git status --porcelain)" ]; then
    echo "Note: this build includes uncommitted changes."
  fi
  # Xcode's own folder, so the archive also shows up in Window > Organizer.
  ARCHIVE="$HOME/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)/PTHelper $STAMP.xcarchive"
  echo "Archiving..."
  run archive xcodebuild archive \
    -project PTHelper.xcodeproj -scheme PTHelper -configuration Release \
    -destination "generic/platform=iOS" \
    -archivePath "$ARCHIVE" -allowProvisioningUpdates
fi

info() { /usr/libexec/PlistBuddy -c "Print :ApplicationProperties:$1" "$ARCHIVE/Info.plist"; }
if [ "$(info CFBundleIdentifier)" != "com.spotlily.PTHelper" ]; then
  echo "That archive is not PT Helper: $(info CFBundleIdentifier)" >&2; exit 1
fi
echo "Archive: $ARCHIVE"
echo "Version $(info CFBundleShortVersionString), build $(info CFBundleVersion)"

cat >"$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$DESTINATION</string>
  <key>teamID</key><string>QSFANY5Q42</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><true/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST

[ "$DESTINATION" = upload ] && echo "Uploading..." || echo "Exporting..."
run "$DESTINATION" xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates

grep -iE "warning:" "$OUT/$DESTINATION.log" | sort -u | head -20 || true
if [ "$DESTINATION" = upload ]; then
  echo "Uploaded. Apple processes the build before it appears in TestFlight."
else
  echo "Exported to: $OUT/export"
fi
echo "Logs: $OUT"
