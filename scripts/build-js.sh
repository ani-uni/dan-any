#!/bin/sh
# 构建 JS MoonBit 产物（ESM + TypeScript 声明）到 bindings/js/moonbit-dist。
set -e
cd "$(dirname "$0")/.."

[ "${DAN_ANY_SKIP_GENERATE:-0}" = "1" ] || ./scripts/generate-code.sh

moon build --target js --release

DIST=bindings/js/moonbit-dist
SRC=_build/js/release/build/bindings/js/src/api
rm -rf "$DIST"
mkdir -p "$DIST"
cp "$SRC/api.js" "$DIST/api.js"
cp "$SRC/api.d.ts" "$DIST/api.d.ts"
cp "$SRC/moonbit.d.ts" "$DIST/moonbit.d.ts"
echo "JS MoonBit artifacts:"
ls -l "$DIST"
