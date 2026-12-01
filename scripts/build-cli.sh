#!/bin/sh
# 构建 native CLI 到 cli/dist/dan-any。
set -e
cd "$(dirname "$0")/.."

moon build --target native --release cli/src/main
SRC=_build/native/release/build/ani-uni/dan-any-cli/main/main.exe
DIST=cli/dist
mkdir -p "$DIST"
cp "$SRC" "$DIST/dan-any"
chmod +x "$DIST/dan-any"
echo "CLI built: $DIST/dan-any"
