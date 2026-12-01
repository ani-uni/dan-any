#!/bin/sh
# 构建 adapter 组件产物到主包 dist/components/<name>/。
# 用法: ./scripts/build-components.sh [component-name]
set -e
cd "$(dirname "$0")/.."

COMPONENTS="${1:-$(find bindings/components -mindepth 1 -maxdepth 1 -type d ! -name dist -exec basename {} \; | sort)}"
for name in $COMPONENTS; do
  [ -d "bindings/components/$name" ] || continue
  echo "== component: $name =="
  for target in js wasm wasm-gc; do
    moon build --target "$target" --release "bindings/components/$name/src/component" >/dev/null
    case "$target" in
      js)
        SRC="_build/js/release/build/ani-uni/dan-any-component-$name/component"
        DIST="bindings/js/dist/components/$name"
        mkdir -p "$DIST"
        cp "$SRC/component.js" "$DIST/component.js"
        cp "$SRC/component.d.ts" "$DIST/component.d.ts" 2>/dev/null || true
        cp "$SRC/moonbit.d.ts" "$DIST/moonbit.d.ts" 2>/dev/null || true
        ;;
      wasm)
        SRC="_build/wasm/release/build/ani-uni/dan-any-component-$name/component/component.wasm"
        DIST="bindings/wasm/dist/components/$name"
        mkdir -p "$DIST"
        cp "$SRC" "$DIST/component.wasm"
        ;;
      wasm-gc)
        SRC="_build/wasm-gc/release/build/ani-uni/dan-any-component-$name/component/component.wasm"
        DIST="bindings/wasm-gc/dist/components/$name"
        mkdir -p "$DIST"
        cp "$SRC" "$DIST/component.wasm"
        ;;
    esac
  done
done
