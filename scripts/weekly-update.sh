#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "=== 1. Syncing latest repository state ==="
git pull --rebase origin main

echo "=== 2. Live-testing and updating channels ==="
python3 -u "$ROOT_DIR/scripts/verify_channels.py"

echo "=== 3. Rebuilding Apple Silicon TvGo.app ==="
"$ROOT_DIR/scripts/build-macos-app.sh"
codesign --verify --deep --strict "$ROOT_DIR/build/TvGo.app"

if [ -w "/Applications" ]; then
  echo "=== 4. Updating /Applications/TvGo.app ==="
  rm -rf "/Applications/TvGo.app"
  ditto "$ROOT_DIR/build/TvGo.app" "/Applications/TvGo.app"
  codesign --verify --deep --strict "/Applications/TvGo.app"
fi

echo "=== 5. Rebuilding Apple Silicon DMG ==="
STAGE_DIR="$ROOT_DIR/build/dmg_stage"
DMG_PATH="$ROOT_DIR/build/TvGo-v1.0.0-macOS-arm64.dmg"
rm -rf "$STAGE_DIR" "$DMG_PATH"
mkdir -p "$STAGE_DIR"
ditto "$ROOT_DIR/build/TvGo.app" "$STAGE_DIR/TvGo.app"
ln -s /Applications "$STAGE_DIR/Applications"
hdiutil create -volname "TvGo" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
rm -rf "$STAGE_DIR"
hdiutil verify "$DMG_PATH"

echo "=== 6. Publishing updates to GitHub (main + Release v1.0.0) ==="
if ! git diff --quiet docs/data/channels.json macos/TvGo/Resources/channels.json android/app/src/main/assets/channels.json; then
  git add docs/data/channels.json macos/TvGo/Resources/channels.json android/app/src/main/assets/channels.json
  git commit -m "chore: weekly verified channel catalog update"
  git push origin main
  if command -v gh >/dev/null 2>&1; then
    gh release upload v1.0.0 "$DMG_PATH" --repo alexjmoore83-spec/TvGo --clobber
  fi
  echo "Published updated channels and DMG release."
else
  echo "Channel catalog unchanged; skipping git push and release upload."
fi
