#!/bin/sh
# 构建 WASM MoonBit 产物到 bindings/wasm/moonbit-dist：
#   dan-any.wasm                 纯核心（仅供仓库内测试，不发布）
#   full/dan-any-full.gc.wasm    full 组合包，wasm-gc 目标（npm 包默认）
#   full/dan-any-full.wasm       full 组合包，线性内存目标（npm 包回退）
set -e
cd "$(dirname "$0")/.."

[ "${DAN_ANY_SKIP_GENERATE:-0}" = "1" ] || ./scripts/generate-code.sh

moon build --target wasm --release
moon build --target wasm-gc --release bindings/exports/full/src/api
moon build --target wasm --release bindings/lite/src/api
moon build --target wasm-gc --release bindings/lite/src/api

DIST=bindings/wasm/moonbit-dist
mkdir -p "$DIST/full" "$DIST/lite"
cp _build/wasm/release/build/bindings/wasm/src/abi/abi.wasm "$DIST/dan-any.wasm"
cp _build/wasm/release/build/bindings/exports/full/src/api/api.wasm "$DIST/full/dan-any-full.wasm"
cp _build/wasm-gc/release/build/bindings/exports/full/src/api/api.wasm "$DIST/full/dan-any-full.gc.wasm"
cp _build/wasm/release/build/bindings/lite/src/api/api.wasm "$DIST/lite/dan-any-lite.wasm"
cp _build/wasm-gc/release/build/bindings/lite/src/api/api.wasm "$DIST/lite/dan-any-lite.gc.wasm"
echo "WASM MoonBit artifacts:"
ls -l "$DIST" "$DIST/full" "$DIST/lite"
