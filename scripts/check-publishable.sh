#!/bin/sh
# 校验 CLI 发布链（离线）：11 个模块都有 license/repository，CLI 包是 executable。
set -e
cd "$(dirname "$0")/.."

MODULES="
generated/dan-any-proto
core/dan-any-core
utils/adapter-common
adapters/bili/common
adapters/bili/xml
adapters/bili/pb
adapters/danuni/common
adapters/danuni/v2-json
adapters/danuni/v2-pb
adapters/danuni/v3-bundle
cli
"

fail=0
for m in $MODULES; do
  [ -f "$m/moon.mod" ] || { echo "FAIL 缺少 $m/moon.mod"; fail=1; continue; }
  grep -q '^license = "[^"]' "$m/moon.mod" || { echo "FAIL $m: 缺少 license"; fail=1; }
  grep -q '^repository = "[^"]' "$m/moon.mod" || { echo "FAIL $m: 缺少 repository"; fail=1; }
done
grep -q 'pkgtype(kind: "executable")' cli/src/main/moon.pkg || {
  echo "FAIL cli/src/main 不是 executable 包"; fail=1
}
[ "$fail" -eq 0 ] && echo "publishable check PASSED (11 modules)" || exit 1
