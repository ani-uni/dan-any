#!/bin/sh
# 构建 WASM 发布产物到 bindings/wasm/dist。
set -e
cd "$(dirname "$0")/.."

moon build --target wasm --release

DIST=bindings/wasm/dist
SRC=_build/wasm/release/build/ani-uni/dan-any-wasm/abi/abi.wasm
mkdir -p "$DIST"
cp "$SRC" "$DIST/dan-any.wasm"
echo "WASM release artifacts:"
ls -l "$DIST"
