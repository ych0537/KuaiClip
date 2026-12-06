#!/bin/bash
# Step 3: publish the notarized build from build-and-notarize.sh as a GitHub release.
#
# Usage: bash scripts/publish-release.sh <version> [release notes]
#   e.g. bash scripts/publish-release.sh 0.9.3 "Xnip-style screenshots"
#
# Checks that release/ holds a notarized build of exactly this version and
# of the current commit, then tags v<version>, pushes, creates the GitHub
# release and uploads KuaiClip.app.zip and KuaiClip.pkg. Nothing is rebuilt.
set -euo pipefail
cd "$(dirname "$0")/.."

REPO="ych0537/KuaiClip"
VERSION="${1:-}"
VERSION="${VERSION#v}"
NOTES="${2:-}"
TAG="v$VERSION"
APP="release/KuaiClip.app"
ZIP="release/KuaiClip.app.zip"
PKG="release/KuaiClip.pkg"
INFO="release/BUILD_INFO"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Usage: $0 <version> [release notes]   (e.g. 0.9.3)" >&2
    exit 1
fi

fail() { echo "ERROR: $*" >&2; exit 1; }

command -v gh >/dev/null || fail "gh (GitHub CLI) not found. Install: brew install gh"
gh auth status >/dev/null 2>&1 || fail "gh is not signed in. Run: gh auth login"

# ─── Is release/ the build we mean to publish? ───────────────
[ -d "$APP" ] && [ -f "$ZIP" ] && [ -f "$PKG" ] && [ -f "$INFO" ] \
    || fail "No finished build in release/. Run: bash scripts/build-and-notarize.sh $VERSION"
BUILD_VERSION="$(grep '^VERSION=' "$INFO" | cut -d= -f2)"
BUILD_COMMIT="$(grep '^COMMIT=' "$INFO" | cut -d= -f2)"
BUILD_DIRTY="$(grep '^DIRTY=' "$INFO" | cut -d= -f2)"
APP_VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"

[ "$BUILD_VERSION" = "$VERSION" ] && [ "$APP_VERSION" = "$VERSION" ] \
    || fail "release/ holds version $BUILD_VERSION (app says $APP_VERSION), not $VERSION. Rebuild."
[ "$BUILD_DIRTY" = "no" ] \
    || fail "release/ was built from uncommitted changes. Commit, then rebuild."
[ -z "$(git status --porcelain)" ] \
    || fail "Working tree has uncommitted changes. Commit them (and rebuild) first."
[ "$(git rev-parse HEAD)" = "$BUILD_COMMIT" ] \
    || fail "release/ was built from commit ${BUILD_COMMIT:0:7}, but HEAD is $(git rev-parse --short HEAD). Rebuild."

echo "→ Checking notarization..."
xcrun stapler validate "$APP" >/dev/null || fail "$APP is not notarized/stapled."
xcrun stapler validate "$PKG" >/dev/null || fail "$PKG is not notarized/stapled."
spctl --assess --type execute "$APP" || fail "Gatekeeper rejects $APP."
echo "✓ App and installer are notarized"

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if git rev-parse "$TAG" >/dev/null 2>&1; then
    [ "$(git rev-list -n 1 "$TAG")" = "$BUILD_COMMIT" ] \
        || fail "Tag $TAG already exists on a different commit."
fi

echo ""
echo "About to publish:"
echo "  Release  $TAG  ($REPO)"
echo "  Commit   $(git log -1 --format='%h %s')"
echo "  Branch   $BRANCH → origin"
echo "  Assets   $ZIP, $PKG"
read -r -p "Publish? [y/N] " answer
[[ "$answer" =~ ^[Yy]$ ]] || { echo "Cancelled."; exit 0; }

git rev-parse "$TAG" >/dev/null 2>&1 || git tag -a "$TAG" -m "$TAG${NOTES:+: $NOTES}"
git push origin "$BRANCH"
git push origin "$TAG"

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
    echo "→ Release $TAG exists, replacing its assets..."
    gh release upload "$TAG" "$ZIP" "$PKG" --repo "$REPO" --clobber
else
    echo "→ Creating release $TAG..."
    if [ -n "$NOTES" ]; then
        gh release create "$TAG" "$ZIP" "$PKG" --repo "$REPO" --title "$TAG" --notes "$NOTES" --generate-notes
    else
        gh release create "$TAG" "$ZIP" "$PKG" --repo "$REPO" --title "$TAG" --generate-notes
    fi
fi

echo ""
echo "✓ Published: https://github.com/$REPO/releases/tag/$TAG"
