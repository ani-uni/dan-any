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
  $(find proto/dan_any proto/compat -name "*.proto" | sort)

# 生成器不写发布元数据：固定注入 license/repository（moon publish 需要）。
GEN_MOD=generated/dan-any-proto/moon.mod
sed -i 's|^license = ""|license = "LGPL-3.0-or-later"|' "$GEN_MOD"
sed -i 's|^repository = ""|repository = "https://github.com/ani-uni/dan-any"|' "$GEN_MOD"

# 生成器按 proto 包末段取别名：dan_any.abi.v1 依赖 dan_any.parser.v1 时两者都是 @v1，
# 与包自身名字冲突；统一改成 @parserproto。
ABI_DIR=generated/dan-any-proto/src/dan_any/abi/v1
sed -i 's|"ani-uni/dan-any-proto/dan_any/parser/v1" @v1|"ani-uni/dan-any-proto/dan_any/parser/v1" @parserproto|' "$ABI_DIR/moon.pkg"
sed -i 's/@v1\./@parserproto./g' "$ABI_DIR"/*.mbt

# 生成代码固定的已知告警（derive 语法、未用 import）统一抑制，保证 moon check 无告警。
for pkg in $(find generated -name moon.pkg); do
  grep -q '^warnings = ' "$pkg" || printf 'warnings = "-deprecated_syntax-unused_package"\n' >> "$pkg"
done

echo "generated OK:"
find generated -type f | sort
