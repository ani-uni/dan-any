#!/bin/sh
# 校验 CLI 发布链（离线）：全部内置模块都有 license/repository，CLI 包是 executable。
set -e
cd "$(dirname "$0")/.."

MODULES=$(grep -oE '^  "[^"]+"' moon.work | cut -d'"' -f2 | grep -v '^vendor/' | grep -v '^bindings/' | grep -v '^cli$' | grep -v '^adapters/all$')
MODULES="$MODULES
adapters/all
cli"

fail=0
for m in $MODULES; do
  [ -f "$m/moon.mod" ] || { echo "FAIL 缺少 $m/moon.mod"; fail=1; continue; }
  grep -q '^license = "[^"]' "$m/moon.mod" || { echo "FAIL $m: 缺少 license"; fail=1; }
  grep -q '^repository = "[^"]' "$m/moon.mod" || { echo "FAIL $m: 缺少 repository"; fail=1; }
done
grep -q 'pkgtype(kind: "executable")' cli/src/main/moon.pkg || {
  echo "FAIL cli/src/main 不是 executable 包"; fail=1
}
[ "$fail" -eq 0 ] && echo "publishable check PASSED" || exit 1
