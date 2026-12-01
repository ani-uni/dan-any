#!/bin/sh
# 构建 JS 发布产物（ESM + TypeScript 声明）到 bindings/js/dist。
set -e
cd "$(dirname "$0")/.."

moon build --target js --release

DIST=bindings/js/dist
SRC=_build/js/release/build/ani-uni/dan-any-js/api
rm -rf "$DIST"
mkdir -p "$DIST"
cp "$SRC/api.js" "$DIST/api.js"
cp "$SRC/api.d.ts" "$DIST/api.d.ts"
cp "$SRC/moonbit.d.ts" "$DIST/moonbit.d.ts"
echo "JS release artifacts:"
ls -l "$DIST"
