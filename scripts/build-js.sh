#!/bin/sh
# 构建 JS MoonBit 产物（ESM + TypeScript 声明）到 bindings/js/moonbit-dist。
set -e
cd "$(dirname "$0")/.."

[ "${DAN_ANY_SKIP_GENERATE:-0}" = "1" ] || ./scripts/generate-code.sh

moon build --target js --release
moon build --target js --release bindings/lite/src/api

DIST=bindings/js/moonbit-dist
SRC=_build/js/release/build/bindings/js/src/api
LITE_SRC=_build/js/release/build/bindings/lite/src/api
rm -rf "$DIST"
mkdir -p "$DIST" "$DIST/lite"
cp "$SRC/api.js" "$DIST/api.js"
cp "$SRC/api.d.ts" "$DIST/api.d.ts"
cp "$SRC/moonbit.d.ts" "$DIST/moonbit.d.ts"
cp "$LITE_SRC/api.js" "$DIST/lite/api.js"
cp "$LITE_SRC/api.d.ts" "$DIST/lite/api.d.ts" 2>/dev/null || true
cp "$LITE_SRC/moonbit.d.ts" "$DIST/lite/moonbit.d.ts" 2>/dev/null || true
node -e '
const fs = require("fs");
const p = process.argv[1];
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
' "$DIST/lite/api.js"
echo "JS MoonBit artifacts:"
ls -l "$DIST" "$DIST/lite"
