#!/bin/sh
# 生成 MoonBit protobuf 代码。版本要求见 scripts/toolchain-versions.env。
# 用法: ./scripts/generate-proto.sh
set -e
cd "$(dirname "$0")/.."

chmod +x scripts/protoc-gen-mbt.sh

protoc \
  --plugin=protoc-gen-mbt=scripts/protoc-gen-mbt.sh \
  --mbt_out=generated \
  --mbt_opt=project_name=dan-any-proto,username=ani-uni,json=false,async=false,source_dir=src \
  -I proto \
  $(find proto/dan_any/v3 proto/compat -name "*.proto" | sort)

echo "generated OK:"
find generated -type f | sort
