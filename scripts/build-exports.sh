#!/bin/sh
# 构建 npm 子路径的 MoonBit JS 产物（core/adapters/plugins）到 bindings/js/moonbit-dist。
# 逐包产物供两个 npm 包的 TS 入口引用类型声明，并作为 interop 测试的基准实现。
# WASM 包不再有逐包产物：它只发布 full 组合包（见 build-wasm.sh）。
set -e
cd "$(dirname "$0")/.."

[ "${DAN_ANY_SKIP_GENERATE:-0}" = "1" ] || ./scripts/generate-code.sh

python3 -I -c '
import json, pathlib
m = json.loads(pathlib.Path("scripts/packages-manifest.json").read_text())
for key in ("core", "plugins"):
    for e in m[key]:
        print(e["npmPath"])
print(m["adaptersAll"]["npmPath"])
for e in m["adapters"]:
    print(e["npmPath"])
' | while IFS= read -r npm_path; do
  [ -n "$npm_path" ] || continue
  pkg="bindings/exports/$npm_path/src/api"
  moon build --target js --release "$pkg" >/dev/null
  dest="bindings/js/moonbit-dist/exports/$npm_path"
  mkdir -p "$dest"
  cp "_build/js/release/build/$pkg/api.js" "$dest/api.js"
  cp "_build/js/release/build/$pkg/api.d.ts" "$dest/api.d.ts" 2>/dev/null || true
  cp "_build/js/release/build/$pkg/moonbit.d.ts" "$dest/moonbit.d.ts" 2>/dev/null || true
done
echo "exports built for js"
