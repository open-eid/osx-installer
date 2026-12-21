#!/bin/bash
# SPDX-FileCopyrightText: Estonian Information System Authority
# SPDX-License-Identifier: LGPL-2.1-or-later

set -euo pipefail

if [[ $# -lt 1 || -z $1 ]]; then
    echo "Usage: $0 <version> [signing certificate CN]" >&2
    exit 1
fi
VERSION=$1
IDENTITY=${2:-}
SOURCE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PACKAGES=$PWD/packages
DMG=$PWD/Open-EID_${VERSION}.dmg
COMPONENTS=(updater.pkg web-eid-native.pkg web-eid-chrome.pkg web-eid-firefox.pkg esteid-ctk-tokend.pkg)

for pkg in "${COMPONENTS[@]}"; do
    if [[ ! -f $PACKAGES/$pkg ]]; then
        echo "Missing input package: $PACKAGES/$pkg" >&2
        exit 1
    fi
done

# Never ship a leftover image from an earlier run
rm -f "$DMG"

# Build in a fresh staging directory, so the source tree is neither read as
# packaging input nor modified, and nothing from an earlier run is picked up
STAGE=$(mktemp -d -t open-eid)
trap 'rm -rf "$STAGE"' EXIT
mkdir "$STAGE/root" "$STAGE/packages" "$STAGE/resources" "$STAGE/dmg"

if [[ $VERSION == *BETA* ]]
then
    cp "$SOURCE/background_beta.png" "$STAGE/resources/background.png"
else
    cp "$SOURCE/background_release.png" "$STAGE/resources/background.png"
fi
cp -R "$SOURCE/resources/" "$STAGE/resources/"
cp "$SOURCE/License.txt" "$STAGE/resources/"
cp -R "$SOURCE/scripts" "$STAGE/scripts"
defaults write "$STAGE/scripts/version.plist" version "$VERSION"
for pkg in "${COMPONENTS[@]}"; do
    cp "$PACKAGES/$pkg" "$STAGE/packages/"
done

ARGS=(--version "$VERSION")
if [[ -n $IDENTITY ]]
then
    ARGS+=(--sign "Developer ID Installer: $IDENTITY")
fi

pkgbuild "${ARGS[@]}" --root "$STAGE/root" --scripts "$STAGE/scripts" --id ee.ria.open-eid \
    "$STAGE/packages/open-eid.pkg"
productbuild "${ARGS[@]}" --distribution "$SOURCE/distribution.xml" \
    --package-path "$STAGE/packages" --resources "$STAGE/resources" "$STAGE/Open-EID.pkg"

# The product archive must contain exactly the declared component packages
expected=$(printf '%s\n' open-eid.pkg "${COMPONENTS[@]}" | tr '[:upper:]' '[:lower:]' | sort)
actual=$(xar -tf "$STAGE/Open-EID.pkg" | grep -E '^[^/]+\.pkg$' | tr '[:upper:]' '[:lower:]' | sort)
if [[ $actual != "$expected" ]]; then
    echo "Unexpected package contents in Open-EID.pkg:" >&2
    diff <(echo "$expected") <(echo "$actual") >&2 || true
    exit 1
fi
if [[ -n $IDENTITY ]]
then
    pkgutil --check-signature "$STAGE/Open-EID.pkg"
fi

cp "$SOURCE/DS_Store" "$STAGE/dmg/.DS_Store"
cp "$STAGE/Open-EID.pkg" "$STAGE/resources/background.png" "$SOURCE/uninstall.sh" "$STAGE/dmg/"
setfile -a E "$STAGE/dmg/Open-EID.pkg"
setfile -a V "$STAGE/dmg/background.png"
hdiutil create "$DMG" -ov -volname Open-EID -srcfolder "$STAGE/dmg"
hdiutil verify "$DMG"

if [[ -n $IDENTITY ]]
then
    codesign -s "Developer ID Application: $IDENTITY" -f "$DMG"
    codesign --verify --strict --verbose=2 "$DMG"
fi
