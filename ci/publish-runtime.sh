#!/usr/bin/env bash
# Uploads the package from ci/build-runtime.sh to GitHub Releases, where the app downloads it.
#
#   ci/publish-runtime.sh <owner/repo>
#
# Everything goes into one release with the fixed tag "runtime"; each upload replaces its files,
# so the app's address never changes:
#   https://github.com/<owner/repo>/releases/download/runtime/manifest.json
# The package is uploaded before manifest.json, so an app never sees a manifest whose package
# is not there yet. Needs the GitHub CLI (brew install gh) signed in with `gh auth login`.
set -euo pipefail

REPO="${1:-${MEDIUM_GITHUB_REPO:-}}"
[ -n "$REPO" ] || { echo "usage: $0 <owner/repo>" >&2; exit 2; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/build/runtime"
TAG="runtime"

command -v gh >/dev/null || { echo "install the GitHub CLI first: brew install gh" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "sign in first: gh auth login" >&2; exit 1; }
[ -f "$WORK/manifest.json" ] || { echo "no package yet: run ci/build-runtime.sh" >&2; exit 1; }

PKG="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["file"])' "$WORK/manifest.json")"
VERSION="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$WORK/manifest.json")"
[ -f "$WORK/$PKG" ] || { echo "missing $WORK/$PKG" >&2; exit 1; }

# The package must match its manifest before anyone can download it.
want="$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["sha256"])' "$WORK/manifest.json")"
got="$(shasum -a 256 "$WORK/$PKG" | cut -d' ' -f1)"
[ "$want" = "$got" ] || { echo "manifest.json does not match $PKG" >&2; exit 1; }

# Only a Developer ID signed loader starts on other people's Macs; a development or ad-hoc
# signature would publish a package that is killed at launch.
CHECK="$(mktemp -d)"; trap 'rm -rf "$CHECK"' EXIT
tar -C "$CHECK" -xf "$WORK/$PKG" ./wine/lib/wine/aarch64-unix/wine.app
codesign -dv "$CHECK/wine/lib/wine/aarch64-unix/wine.app" 2>&1 | grep -q "Authority=Developer ID Application" \
  || { echo "wine.app is not signed with a Developer ID: this package only runs on the build Mac, not publishing" >&2; exit 1; }

if ! gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release create "$TAG" --repo "$REPO" --title "Medium-Laufzeit" \
    --notes "Wine, FEX, DXMT, vkd3d-proton, KosmicKrisp und MoltenVK für Medium, nur arm64. Die App lädt das Paket selbst."
fi
gh release upload "$TAG" "$WORK/$PKG" --repo "$REPO" --clobber
gh release upload "$TAG" "$WORK/manifest.json" --repo "$REPO" --clobber
gh release edit "$TAG" --repo "$REPO" --title "Medium-Laufzeit $VERSION"

URL="https://github.com/$REPO/releases/download/$TAG/manifest.json"
echo "published $PKG"
echo "build the app with:  MEDIUM_RUNTIME_URL=$URL ci/build-app.sh"
