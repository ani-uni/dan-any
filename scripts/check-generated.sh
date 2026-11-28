#!/bin/sh
# 生成漂移检查：重新生成并与提交内容比对，确认生成过程可复现、无手动编辑。
# 用法: ./scripts/check-generated.sh （先运行 ./scripts/generate-proto.sh 得到基线）
set -e
cd "$(dirname "$0")/.."

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# 以当前 generated/ 为基线拷贝
cp -r generated "$TMP/baseline"

# 重新生成
rm -rf generated
mkdir generated
./scripts/generate-proto.sh >/dev/null

# 比对（排除 moon build 副产品 pkg.generated.mbti）
if diff -r -x "pkg.generated.mbti" "$TMP/baseline" generated >/dev/null 2>&1; then
  echo "generated check PASSED: 重新生成产物与基线逐字节一致"
else
  echo "generated check FAILED: 存在漂移，差异如下："
  diff -r -x "pkg.generated.mbti" "$TMP/baseline" generated | head -40
  exit 1
fi
