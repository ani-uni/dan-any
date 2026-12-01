#!/bin/sh
# 构建 npm 子路径导出产物（core/adapters/plugins）。
# 用法: ./scripts/build-exports.sh [js|wasm|all]
set -e
cd "$(dirname "$0")/.."

TARGET="${1:-all}"

[ "${DAN_ANY_SKIP_GENERATE:-0}" = "1" ] || ./scripts/generate-code.sh

build_for_target() {
  target="$1"
  case "$target" in
    js)   out=bindings/js/moonbit-dist ;;
    wasm) out=bindings/wasm/moonbit-dist ;;
    *) echo "unknown target: $target" >&2; exit 1 ;;
  esac
  grep -v '^#' scripts/exports-manifest.tsv | while IFS="$(printf '\t')" read -r npm_path pkg_path; do
    [ -n "$npm_path" ] || continue
    pkg="bindings/exports/$npm_path/src/api"
    moon build --target "$target" --release "$pkg" >/dev/null
    dest="$out/exports/$npm_path"
    mkdir -p "$dest"
    if [ "$target" = js ]; then
      cp "_build/js/release/build/$pkg/api.js" "$dest/api.js"
      cp "_build/js/release/build/$pkg/api.d.ts" "$dest/api.d.ts" 2>/dev/null || true
      cp "_build/js/release/build/$pkg/moonbit.d.ts" "$dest/moonbit.d.ts" 2>/dev/null || true
    else
      cp "_build/wasm/release/build/$pkg/api.wasm" "$dest/api.wasm"
    fi
  done
  echo "exports built for $target"
}

if [ "$TARGET" = all ]; then
  build_for_target js
  build_for_target wasm
else
  build_for_target "$TARGET"
fi
