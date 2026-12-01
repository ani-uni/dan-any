#!/bin/sh
# 构建 WASM MoonBit 产物到 bindings/wasm/moonbit-dist。
set -e
cd "$(dirname "$0")/.."

[ "${DAN_ANY_SKIP_GENERATE:-0}" = "1" ] || ./scripts/generate-code.sh

moon build --target wasm --release

DIST=bindings/wasm/moonbit-dist
SRC=_build/wasm/release/build/bindings/wasm/src/abi/abi.wasm
mkdir -p "$DIST"
cp "$SRC" "$DIST/dan-any.wasm"
echo "WASM MoonBit artifacts:"
ls -l "$DIST"
