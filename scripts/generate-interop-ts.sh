#!/bin/sh
# 重新生成 interop 的 TS protobuf 绑定（protoc-gen-es）。
# 与 scripts/generate-proto.sh 同源：全部 dan_any proto + compat proto。
# 用法: ./scripts/generate-interop-ts.sh
set -e
cd "$(dirname "$0")/.."

PLUGIN="interop/node_modules/.bin/protoc-gen-es"
if [ ! -x "$PLUGIN" ]; then
  echo "缺少 $PLUGIN —— 请先在 interop/ 执行 bun install" >&2
  exit 1
fi

rm -rf interop/gen
mkdir -p interop/gen
protoc \
  --plugin=protoc-gen-es="$PLUGIN" \
  --es_out=interop/gen \
  --es_opt=target=ts \
  -I proto \
  $(find proto/dan_any proto/compat -name "*.proto" | sort)

echo "interop TS generated:"
find interop/gen -type f | sort | head -20
