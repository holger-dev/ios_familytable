#!/bin/sh
# Baut Familientisch für TestFlight.
#
#   scripts/testflight.sh --nur-archiv   Release-Build für Geräte, OHNE Signatur (prüft nur, ob alles baut)
#   scripts/testflight.sh                Archiv signieren und als .ipa nach build/testflight/export exportieren
#   scripts/testflight.sh --hochladen    wie oben, aber direkt zu App Store Connect hochladen
#
# Voraussetzungen fürs Signieren und Hochladen:
#   - In Xcode (Einstellungen → Accounts) ist das Apple-Developer-Konto angemeldet (Team STPC9PGU2D).
#   - In App Store Connect gibt es die App mit der Bundle-ID familientisch.heidkamp.dev.
# Xcode legt App-ID, Zertifikat („Apple Distribution“) und Profile dabei automatisch an
# (-allowProvisioningUpdates). Die Build-Nummer ist Datum und Uhrzeit, damit sie immer steigt.
set -eu
cd "$(dirname "$0")/.."

MODE="export"
case "${1:-}" in
  --nur-archiv) MODE="unsigned" ;;
  --hochladen)  MODE="upload" ;;
  "")           ;;
  *) echo "Unbekannte Option: $1" >&2; exit 1 ;;
esac

TEAM="STPC9PGU2D"
OUT="build/testflight"
ARCHIVE="$OUT/Familientisch.xcarchive"
BUILD_NUMBER="$(date +%Y%m%d%H%M)"
mkdir -p "$OUT"

command -v xcodegen >/dev/null || { echo "xcodegen fehlt: brew install xcodegen" >&2; exit 1; }
xcodegen generate

echo "==> Archiv bauen (Build $BUILD_NUMBER, Modus: $MODE)"
if [ "$MODE" = "unsigned" ]; then
  xcodebuild -project Familientisch.xcodeproj -scheme Familientisch -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    archive
  echo "Fertig (unsigniert): $ARCHIVE"
  exit 0
fi

xcodebuild -project Familientisch.xcodeproj -scheme Familientisch -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic \
  -allowProvisioningUpdates archive

DESTINATION="export"
[ "$MODE" = "upload" ] && DESTINATION="upload"
cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>${DESTINATION}</string>
  <key>teamID</key><string>${TEAM}</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>testFlightInternalTestingOnly</key><false/>
</dict>
</plist>
PLIST

echo "==> Exportieren ($DESTINATION)"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates

if [ "$MODE" = "upload" ]; then
  echo "Hochgeladen. In App Store Connect → TestFlight erscheint Build $BUILD_NUMBER nach der Verarbeitung (meist 5–20 Minuten)."
else
  echo "Exportiert nach $OUT/export (zum Hochladen: scripts/testflight.sh --hochladen oder die App „Transporter“)."
fi
