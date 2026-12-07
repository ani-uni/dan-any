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

# adapters/catalog 不在 exports-manifest（无 MoonBit wrapper）：校验 TSV ↔ 两个包的 TS 入口/exports map。
for pkg in js wasm; do
  [ -f "bindings/$pkg/src/ts/exports/adapters/catalog/index.ts" ] || { echo "FAIL adapters/catalog: 缺 $pkg TS 入口"; fail=1; }
  grep -q '"./adapters/catalog"' "bindings/$pkg/package.json" || { echo "FAIL adapters/catalog: 缺 $pkg exports map"; fail=1; }
done
while IFS="$(printf '\t')" read -r npm_path _rest; do
  [ -n "$npm_path" ] || continue
  grep -q "\"$npm_path\"" bindings/js/src/ts/exports/adapters/catalog/index.ts || { echo "FAIL adapters/catalog: $npm_path 缺项"; fail=1; }
done <<EOF
$(grep -v '^#' scripts/adapter-catalog.tsv | cut -f1)
EOF

[ "$fail" -eq 0 ] && echo "exports check PASSED" || exit 1
