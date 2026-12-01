#!/bin/sh
# 校验适配器子包独立性（P5）：
# - 每个 adapter 模块只依赖 proto/core/utils/第三方库与同平台 -common 模块；
# - 不允许依赖其它格式的 adapter 模块（bili-pb-bstar → bili-pb 为已定案例外）。
set -e
cd "$(dirname "$0")/.."

fail=0
count=0
for mod in adapters/*/*/moon.mod; do
  [ -f "$mod" ] || continue
  # adapters/all 是汇总注册表，必须依赖全体 adapter（不是单平台适配器）
  [ "$mod" = "adapters/all/moon.mod" ] && continue
  count=$((count + 1))
  dir=$(dirname "$mod")
  platform=$(echo "$dir" | cut -d/ -f2)
  modname=$(sed -n 's/^name = "\(.*\)"/\1/p' "$mod")
  imports=$(grep -oE '"[^"]+@[0-9][^"]*"' "$mod" | tr -d '"' | sed 's/@.*//')
  for imp in $imports; do
    case "$imp" in
      ani-uni/dan-any-proto|ani-uni/dan-any-core|ani-uni/dan-any-util-adapter-common)
        ;;
      "ani-uni/dan-any-adapter-${platform}-common")
        ;;
      ani-uni/dan-any-adapter-bili-pb|ani-uni/dan-any-adapter-bili-common)
        if [ "$modname" = "ani-uni/dan-any-adapter-bili-pb-bstar" ]; then
          : # 已定案：bili-pb-bstar 是 bili-pb 的 bstar 变体（复用 bili-common 语义映射）
        else
          echo "FAIL $dir: 不允许的依赖 $imp"
          fail=1
        fi
        ;;
      ani-uni/dan-any-adapter-*)
        echo "FAIL $dir: 依赖了其它格式 adapter 模块 $imp"
        fail=1
        ;;
      moonbitlang/*|moonbitstack/*|prowk/*|Milky2018/*|moonbit-community/*)
        ;;
      *)
        echo "FAIL $dir: 未知依赖 $imp"
        fail=1
        ;;
    esac
  done
done

if [ "$fail" -ne 0 ]; then
  echo "adapter independence check FAILED"
  exit 1
fi
echo "adapter independence check PASSED ($count modules)"
