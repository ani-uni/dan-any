#!/bin/sh
# 生成全部自动生成代码（不入库）。构建、检查、测试前应先跑本脚本。
# 顺序：proto → 接口快照(.mbti) → npm 子路径包装 → npm 子路径 TS 入口 → interop TS。
set -e
cd "$(dirname "$0")/.."

./scripts/generate-proto.sh

# 重新生成所有包的 pkg.generated.mbti（generate-exports.py 依赖 adapter 的接口快照）。
moon info >/dev/null

python3 -I scripts/generate-exports.py
python3 -I scripts/generate-export-ts.py

# interop 的 TS protobuf 绑定需要 protoc-gen-es；缺失时先用 vp 安装依赖。
if [ ! -x interop/node_modules/.bin/protoc-gen-es ]; then
  (cd interop && vp install >/dev/null)
fi
./scripts/generate-interop-ts.sh >/dev/null

# npm 共用 TS 源码使用同一份生成的 protobuf schema。
rm -rf bindings/npm-shared/src/gen
mkdir -p bindings/npm-shared/src/gen
cp -r interop/gen/dan_any interop/gen/compat bindings/npm-shared/src/gen/ 2>/dev/null || cp -r interop/gen/dan_any bindings/npm-shared/src/gen/

# 两个 npm 包的 ./gen/* 子路径：把生成的 proto TS 复制到打包入口树。
for target in js wasm; do
  rm -rf "bindings/$target/src/ts/gen"
  mkdir -p "bindings/$target/src/ts/gen"
  cp -r bindings/npm-shared/src/gen/dan_any "bindings/$target/src/ts/gen/"
  if [ -d bindings/npm-shared/src/gen/compat ]; then
    cp -r bindings/npm-shared/src/gen/compat "bindings/$target/src/ts/gen/"
  fi
done

echo "code generation complete"
