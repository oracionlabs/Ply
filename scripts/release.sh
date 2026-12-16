#!/bin/zsh
# Build Ply, publish GitHub release, update Homebrew cask + landing page download.
# Usage:
#   ./scripts/release.sh           # uses CFBundleShortVersionString from Info.plist
#   ./scripts/release.sh 1.1.1     # bump version first
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HOME_PAGE="${PLY_HOMEPAGE:-$ROOT/../homepage}"
TAP="${PLY_TAP:-$ROOT/../homebrew-ply}"
CASK="$TAP/Casks/ply.rb"
PLY_PAGE="$HOME_PAGE/src/pages/ply/index.astro"
DOWNLOADS="$HOME_PAGE/public/downloads"

if [[ -f "$HOME/.orca/bots/oracionlabs/credentials/company.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$HOME/.orca/bots/oracionlabs/credentials/company.env"
  set +a
  export GH_TOKEN="${GITHUB_PAT:-${GH_TOKEN:-}}"
fi

VERSION="${1:-}"
if [[ -n "$VERSION" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$ROOT/Resources/Info.plist"
  BUILD="$(echo "$VERSION" | awk -F. '{print ($1*100)+($2*10)+$3}')"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$ROOT/Resources/Info.plist" 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $BUILD" "$ROOT/Resources/Info.plist"
else
  VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")"
fi

echo "==> Releasing Ply $VERSION"

pkill -f 'Ply.app/Contents/MacOS/Ply' 2>/dev/null || true
sleep 0.3
"$ROOT/build.sh"

ZIP_DIR="$(mktemp -d)"
ZIP="$ZIP_DIR/Ply-${VERSION}.zip"
ditto -c -k --keepParent /Applications/Ply.app "$ZIP"
SHA="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
echo "$SHA  Ply-${VERSION}.zip" > "$ZIP_DIR/Ply-${VERSION}.sha256"
echo "SHA-256: $SHA"

# Landing downloads
if [[ -d "$DOWNLOADS" ]]; then
  cp "$ZIP" "$DOWNLOADS/Ply-${VERSION}.zip"
  cp "$ZIP_DIR/Ply-${VERSION}.sha256" "$DOWNLOADS/Ply-${VERSION}.sha256"
  ln -sf "Ply-${VERSION}.zip" "$DOWNLOADS/Ply-latest.zip"
fi

# Landing page constants
if [[ -f "$PLY_PAGE" ]]; then
  perl -i -pe "s/const version = \"[^\"]+\";/const version = \"$VERSION\";/" "$PLY_PAGE"
  perl -0777 -i -pe "s/const sha256\\s*=\\s*\"[^\"]+\";/const sha256 = \"$SHA\";/s" "$PLY_PAGE"
fi

# Homebrew cask
if [[ -f "$CASK" ]]; then
  perl -i -pe "s/version \"[^\"]+\"/version \"$VERSION\"/" "$CASK"
  perl -i -pe "s/sha256 \"[^\"]+\"/sha256 \"$SHA\"/" "$CASK"
fi

# GitHub release (repo must already exist)
cd "$ROOT"
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git add Resources/Info.plist README.md docs 2>/dev/null || true
  if ! git diff --cached --quiet 2>/dev/null; then
    GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-OracionLabs}" \
    GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-oracionlabs@gmail.com}" \
    GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-OracionLabs}" \
    GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-oracionlabs@gmail.com}" \
    git commit -m "Release v${VERSION}"
  fi
  git push origin HEAD 2>/dev/null || true

  if command -v gh >/dev/null; then
    if gh release view "v${VERSION}" >/dev/null 2>&1; then
      gh release upload "v${VERSION}" "$ZIP" "$ZIP_DIR/Ply-${VERSION}.sha256" --clobber
    else
      gh release create "v${VERSION}" "$ZIP" "$ZIP_DIR/Ply-${VERSION}.sha256" \
        --title "Ply ${VERSION}" \
        --notes "Ply ${VERSION} — https://oracionlabs.com/ply/

\`\`\`bash
brew tap oracionlabs/ply
brew install --cask ply
\`\`\`"
    fi
  fi
fi

# Push tap
if [[ -d "$TAP/.git" ]]; then
  cd "$TAP"
  git add Casks/ply.rb
  if ! git diff --cached --quiet; then
    GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-OracionLabs}" \
    GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-oracionlabs@gmail.com}" \
    GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-OracionLabs}" \
    GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-oracionlabs@gmail.com}" \
    git commit -m "ply ${VERSION}"
    git push origin HEAD
  fi
fi

echo ""
echo "Done. Next:"
echo "  • Commit/push homepage if downloads or ply/index.astro changed"
echo "  • brew update && brew upgrade --cask ply"
echo "  Zip: $ZIP"
