#!/bin/sh
# 校验 npm exports manifest ↔ wrapper ↔ TS 入口 ↔ package.json exports 一致。
set -e
cd "$(dirname "$0")/.."

fail=0
while IFS="$(printf '\t')" read -r npm_path pkg_path; do
  [ -n "$npm_path" ] || continue
  for pkg in js wasm; do
    [ -f "bindings/exports/$npm_path/src/api/api.mbt" ] || { echo "FAIL $npm_path: 缺 wrapper"; fail=1; }
    [ -f "bindings/$pkg/src/ts/exports/$npm_path/index.ts" ] || { echo "FAIL $npm_path: 缺 $pkg TS 入口"; fail=1; }
    grep -q "\"./$npm_path\"" "bindings/$pkg/package.json" || { echo "FAIL $npm_path: 缺 $pkg exports map"; fail=1; }
  done
done <<EOF
$(grep -v '^#' scripts/exports-manifest.tsv)
EOF

[ "$fail" -eq 0 ] && echo "exports check PASSED" || exit 1
