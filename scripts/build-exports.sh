#!/bin/sh
# 构建 npm 子路径的 MoonBit JS 产物（Full core/adapters/plugins + 独立 Lite watermark/script-convert）到 bindings/js/moonbit-dist。
# WASM 包只发布 full 组合包与 lite 组合包（见 build-wasm.sh）。
set -e
cd "$(dirname "$0")/.."

[ "${DAN_ANY_SKIP_GENERATE:-0}" = "1" ] || ./scripts/generate-code.sh

PATHS=$(python3 -I -c '
import json, pathlib
m = json.loads(pathlib.Path("scripts/packages-manifest.json").read_text())
for key in ("core", "plugins"):
    for e in m[key]:
        print(e["npmPath"])
print(m["adaptersAll"]["npmPath"])
for e in m["adapters"]:
    print(e["npmPath"])
print("lite/plugins/script-convert")
print("lite/plugins/watermark")
')

PKGS=""
for npm_path in $PATHS; do
  PKGS="$PKGS bindings/exports/$npm_path/src/api"
done
# shellcheck disable=SC2086
moon build --target js --release $PKGS >/dev/null

for npm_path in $PATHS; do
  pkg="bindings/exports/$npm_path/src/api"
  dest="bindings/js/moonbit-dist/exports/$npm_path"
  mkdir -p "$dest"
  cp "_build/js/release/build/$pkg/api.js" "$dest/api.js"
  cp "_build/js/release/build/$pkg/api.d.ts" "$dest/api.d.ts" 2>/dev/null || true
  cp "_build/js/release/build/$pkg/moonbit.d.ts" "$dest/moonbit.d.ts" 2>/dev/null || true
done

node -e '
const fs = require("fs");
const path = require("path");
function walk(dir) {
  if (!fs.existsSync(dir)) return;
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p);
    else if (e.name === "api.js") {
      let code = fs.readFileSync(p, "utf8");
      code = code.replace(
        /^function ([A-Za-z0-9_$]+)(\([^)]*\)\s*\{[\s\S]*?^\})\n\1\.prototype\.\$tag = (-?\d+);/gm,
        "const $1 = /*@__PURE__*/ (() => { function $1$2 $1.prototype.$tag = $3; return $1; })();"
      );
      code = code
        .replace(/^(var [^\n=]+ = )(new [A-Za-z0-9_$]+\()/gm, "$1/*@__PURE__*/ $2")
        .replace(/^(var [^\n=]+ = )(\(\([^\n]*\)\s*=>)/gm, "$1/*@__PURE__*/ $2")
        .replace(/^(var [^\n=]+ = )(\(\(\)\s*=>)/gm, "$1/*@__PURE__*/ $2");
      fs.writeFileSync(p, code);
    }
  }
}
walk("bindings/js/moonbit-dist/exports/lite");
'
echo "exports built for js"
