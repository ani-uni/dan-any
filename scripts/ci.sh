#!/bin/sh
# CI / 本地完整校验：先自动生成代码，再跑四目标测试与全部检查。
set -e
cd "$(dirname "$0")/.."

# 先按锁文件安装（CI 用 frozen），保证 generate-code 不会触发非锁定安装。
CI_FLAG=""
[ -n "${CI:-}" ] && CI_FLAG="--frozen-lockfile"
(cd interop && vp install $CI_FLAG)
(cd bindings/js && vp install $CI_FLAG)
(cd bindings/wasm && vp install $CI_FLAG)

./scripts/generate-code.sh

moon check
moon test
moon test --target js
moon test --target wasm
moon test --target wasm-gc

./scripts/check-toolchain.sh
./scripts/check-generated.sh
./scripts/check-adapter-independence.sh
./scripts/check-exports.sh
./scripts/check-lite-sync.sh

(cd interop && vp test)
(cd bindings/js && vp check && vp pack)
(cd bindings/wasm && vp check && vp pack)

echo "ci checks PASSED"
