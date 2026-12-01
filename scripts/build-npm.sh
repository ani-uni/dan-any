#!/bin/sh
# 构建两个 npm 包：先完成全部自动生成代码，再构建 MoonBit 产物，最后 vp pack。
set -e
cd "$(dirname "$0")/.."

./scripts/generate-code.sh

export DAN_ANY_SKIP_GENERATE=1
./scripts/build-js.sh
./scripts/build-wasm.sh
./scripts/build-exports.sh

unset DAN_ANY_SKIP_GENERATE

(cd bindings/js && vp install && vp pack)
(cd bindings/wasm && vp install && vp pack)

echo "npm packages built: bindings/js/dist, bindings/wasm/dist"
