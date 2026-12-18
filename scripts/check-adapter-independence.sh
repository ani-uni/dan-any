#!/bin/sh
# 校验适配器子包独立性：单模块下每个 adapter 子包只能依赖 proto/core/utils/同平台 common。
set -e
cd "$(dirname "$0")/.."

fail=0
count=0
for pkg in adapters/*/*/src/*/moon.pkg; do
  [ -f "$pkg" ] || continue
  count=$((count + 1))
  dir=$(dirname "$(dirname "$pkg")")
  platform=$(echo "$dir" | cut -d/ -f2)
  imports=$(grep -oE '"ani-uni/dan-any/v3/[^"]+"' "$pkg" | tr -d '"')
  for imp in $imports; do
    case "$imp" in
      ani-uni/dan-any/v3/generated/dan-any-proto/src/*|ani-uni/dan-any/v3/core/dan-any-core/src/*|ani-uni/dan-any/v3/utils/adapter-common/src/*) ;;
      "ani-uni/dan-any/v3/adapters/${platform}/common/src/"*) ;;
      ani-uni/dan-any/v3/adapters/bili/pb/src/*|ani-uni/dan-any/v3/adapters/bili/common/src/*)
        if echo "$pkg" | grep -q 'adapters/bili/pb-bstar/'; then
          : # 已定案：bili-pb-bstar 是 bili-pb 的 bstar 变体
        else
          echo "FAIL $pkg: 不允许的依赖 $imp"; fail=1
        fi
        ;;
      ani-uni/dan-any/v3/adapters/danuni/v2-pb/src/*|ani-uni/dan-any/v3/adapters/danuni/v2-json/src/*)
        if echo "$pkg" | grep -q 'adapters/generic/ass/'; then
          : # 已定案：ASS 官方包读取 v2 raw 需复用 danuni v2 适配器
        else
          echo "FAIL $pkg: 不允许的依赖 $imp"; fail=1
        fi
        ;;
      ani-uni/dan-any/v3/adapters/*)
        echo "FAIL $pkg: 依赖了其它适配器 $imp"; fail=1
        ;;
      *) ;;
    esac
  done
done
[ "$fail" -ne 0 ] && { echo "adapter independence check FAILED"; exit 1; }
echo "adapter independence check PASSED ($count packages)"
