#!/bin/sh
# 校验组件导出面（每个组件的 JS 产物必须含 4 个导出）。
set -e
cd "$(dirname "$0")/.."
fail=0
for name in $(find bindings/components -mindepth 1 -maxdepth 1 -type d ! -name dist -exec basename {} \; | sort); do
  [ -f "bindings/components/$name/src/component/component.mbt" ] || continue
  for export in component_info component_detect component_import component_export; do
    if ! grep -q "#export_name(\"$export\")" "bindings/components/$name/src/component/component.mbt"; then
      echo "FAIL $name: 缺少导出 $export"
      fail=1
    fi
  done
done
[ "$fail" -eq 0 ] && echo "components check PASSED" || exit 1
