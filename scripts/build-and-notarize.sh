#!/bin/bash
# Step 1: build, sign (Developer ID) and notarize KuaiClip for GitHub distribution.
#
# Usage: bash scripts/build-and-notarize.sh <version>
#   e.g. bash scripts/build-and-notarize.sh 0.9.3
#
# Output (in release/):
#   KuaiClip.app       signed, notarized and stapled — test this one locally
#   KuaiClip.app.zip   for the GitHub release
#   KuaiClip.pkg       signed installer, notarized and stapled
#   BUILD_INFO         version and git commit, checked by publish-release.sh
#
# Optional environment:
#   SIGN_IDENTITY            "Developer ID Application: …" (auto-detected)
#   INSTALLER_SIGN_IDENTITY  "Developer ID Installer: …"   (auto-detected)
#   NOTARY_KEYCHAIN_PROFILE  notarytool profile (default: KuaiClip-notary)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
VERSION="${VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Usage: $0 <version>   (e.g. 0.9.3)" >&2
    exit 1
fi

# SwiftPM needs Xcode's actool for the asset catalog; Command Line Tools
# alone cannot build it.
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

find_identity() {
    security find-identity -v 2>/dev/null | grep "$1" | head -1 | sed -E 's/.*"(.*)"/\1/'
}
SIGN_IDENTITY="${SIGN_IDENTITY:-$(find_identity 'Developer ID Application')}"
INSTALLER_SIGN_IDENTITY="${INSTALLER_SIGN_IDENTITY:-$(find_identity 'Developer ID Installer')}"
if [ -z "$SIGN_IDENTITY" ]; then
    echo "ERROR: No 'Developer ID Application' certificate found in the keychain." >&2
    exit 1
fi
if [ -z "$INSTALLER_SIGN_IDENTITY" ]; then
    echo "ERROR: No 'Developer ID Installer' certificate found in the keychain." >&2
    exit 1
fi

COMMIT="$(git rev-parse HEAD)"
DIRTY="no"
if [ -n "$(git status --porcelain)" ]; then
    DIRTY="yes"
    echo "! Working tree has uncommitted changes. This build is fine for testing,"
    echo "  but publish-release.sh will refuse it: commit first, then rebuild."
fi

echo "→ Version:   $VERSION"
echo "→ App ID:    $SIGN_IDENTITY"
echo "→ Installer: $INSTALLER_SIGN_IDENTITY"
echo ""

echo "→ Building (release)..."
swift build -c release

echo "→ Packaging and signing..."
rm -f release/BUILD_INFO
SIGN_IDENTITY="$SIGN_IDENTITY" \
INSTALLER_SIGN_IDENTITY="$INSTALLER_SIGN_IDENTITY" \
BUILD_DIR=.build/release \
VERSION="$VERSION" \
    bash scripts/package.sh

echo "→ Notarizing (uploads to Apple, usually a few minutes)..."
bash scripts/notarize.sh

cat > release/BUILD_INFO <<INFO
VERSION=$VERSION
COMMIT=$COMMIT
DIRTY=$DIRTY
INFO

echo ""
echo "✓ KuaiClip $VERSION is signed, notarized and stapled."
echo "  Test:    open release/KuaiClip.app   (quit the running KuaiClip first)"
echo "  Publish: bash scripts/publish-release.sh $VERSION"
