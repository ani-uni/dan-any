#!/bin/sh
# 校验单模块发布配置：根 moon.mod 元信息完整，CLI 包是 executable。
set -e
cd "$(dirname "$0")/.."

fail=0
grep -q '^name = "ani-uni/dan-any/v3"' moon.mod || { echo "FAIL 根模块名不是 ani-uni/dan-any/v3"; fail=1; }
for key in license repository; do
  grep -q "^$key = \"[^\"]" moon.mod || { echo "FAIL 根 moon.mod 缺少 $key"; fail=1; }
done
grep -q 'pkgtype(kind: "executable")' cli/src/main/moon.pkg || {
  echo "FAIL cli/src/main 不是 executable 包"; fail=1
}
[ "$fail" -eq 0 ] && echo "publishable check PASSED (single module ani-uni/dan-any/v3)" || exit 1
