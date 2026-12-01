#!/bin/sh
# 构建 native CLI 到 cli/dist/dan-any。
set -e
cd "$(dirname "$0")/.."

[ "${DAN_ANY_SKIP_GENERATE:-0}" = "1" ] || ./scripts/generate-code.sh

moon build --target native --release cli/src/main
SRC=_build/native/release/build/cli/src/main/main.exe
DIST=cli/dist
mkdir -p "$DIST"
cp "$SRC" "$DIST/dan-any"
chmod +x "$DIST/dan-any"
echo "CLI built: $DIST/dan-any"
