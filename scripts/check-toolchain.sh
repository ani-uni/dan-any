#!/bin/sh
# 工具链版本核对（对照 scripts/toolchain-versions.env）。
# 生成产物可复现的前提：本脚本在 CI 与本地都必须通过。
set -e
cd "$(dirname "$0")/.."

# shellcheck disable=SC1091
. ./scripts/toolchain-versions.env

fail=0

check() {
  name="$1"; expected="$2"; actual="$3"
  if echo "$actual" | grep -q "$expected"; then
    echo "OK   $name: $actual"
  else
    echo "FAIL $name: expected '$expected', got '$actual'"
    fail=1
  fi
}

MOON_ACTUAL=$(moon version 2>&1 | head -1)
check "MoonBit toolchain" "$MOON_TOOLCHAIN" "$MOON_ACTUAL"

PROTOC_ACTUAL=$(protoc --version 2>&1)
check "protoc" "$PROTOC" "$PROTOC_ACTUAL"

GEN_MBT_ACTUAL=$(grep -o 'protoc-gen-mbt@[0-9.]*' scripts/protoc-gen-mbt.sh || true)
check "protoc-gen-mbt (wrapper)" "$PROTOC_GEN_MBT" "$GEN_MBT_ACTUAL"

RUNTIME_ACTUAL=$(grep -o 'moonbitlang/protobuf@[0-9.]*' generated/dan-any-proto/moon.mod || true)
check "protobuf runtime (generated moon.mod)" "$PROTOBUF_RUNTIME" "$RUNTIME_ACTUAL"

if [ "$fail" -ne 0 ]; then
  echo "toolchain check FAILED"
  exit 1
fi
echo "toolchain check PASSED"
