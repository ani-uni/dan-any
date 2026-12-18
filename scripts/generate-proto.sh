#!/bin/sh
# 生成 MoonBit protobuf 代码。版本要求见 scripts/toolchain-versions.env。
# 用法: ./scripts/generate-proto.sh
set -e
cd "$(dirname "$0")/.."

chmod +x scripts/protoc-gen-mbt.sh
rm -rf generated
mkdir -p generated

protoc \
  --plugin=protoc-gen-mbt=scripts/protoc-gen-mbt.sh \
  --mbt_out=generated \
  --mbt_opt=project_name=dan-any-proto,username=ani-uni,json=false,async=false,source_dir=src \
  -I proto \
  $(find proto/dan_any proto/compat -name "*.proto" | sort)

# 生成代码的包路径改成单模块下的子包路径。
for pkg in $(find generated -name moon.pkg); do
  sed -i 's|"ani-uni/dan-any-proto/|"ani-uni/dan-any/v3/generated/dan-any-proto/src/|g' "$pkg"
  grep -q '^warnings = ' "$pkg" || printf 'warnings = "-deprecated_syntax-unused_package"\n' >> "$pkg"
done

# 生成器按 proto 包末段取别名：dan_any.abi.v1 依赖 dan_any.parser.v1 时两者都是 @v1，
# 与包自身名字冲突；统一改成 @parserproto。
ABI_DIR=generated/dan-any-proto/src/dan_any/abi/v1
sed -i 's|"ani-uni/dan-any/v3/generated/dan-any-proto/src/dan_any/parser/v1" @v1|"ani-uni/dan-any/v3/generated/dan-any-proto/src/dan_any/parser/v1" @parserproto|' "$ABI_DIR/moon.pkg"
sed -i 's/@v1\./@parserproto./g' "$ABI_DIR"/*.mbt

# 单模块发布：生成器写出的子 moon.mod 会形成独立模块，必须删除。
rm -f generated/dan-any-proto/moon.mod

echo "generated OK:"
find generated -type f | sort
