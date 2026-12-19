#!/bin/sh
# 发布 CLI 依赖链到 Mooncakes（按拓扑序），使发布后可：
#   moonx ani-uni/dan-any/v3/cli/src/main@<version> detect|import|export ...
# 默认 dry-run 校验；实际发布需登录 Mooncakes 并传 --yes。
set -e
cd "$(dirname "$0")/.."

MODE="${1:---dry-run}"
case "$MODE" in
  --dry-run) FLAGS="--dry-run" ;;
  --yes) FLAGS="" ;;
  *) echo "usage: $0 [--dry-run|--yes]" >&2; exit 2 ;;
esac

VERSION=$(./scripts/version.sh)

# 单模块发布：只需发布根目录 ani-uni/dan-any/v3，CLI 作为其中子包。
echo "== publish . (ani-uni/dan-any/v3) =="
moon publish $FLAGS

echo
echo "发布完成后使用："
echo "  moonx ani-uni/dan-any/v3/cli/src/main@$VERSION detect <file>"
echo "  moonx ani-uni/dan-any/v3/cli/src/main@$VERSION import <file> -o out.binpb"
echo "  moonx ani-uni/dan-any/v3/cli/src/main@$VERSION export out.binpb --adapter dan_any.adapter.bili-xml -o out.xml"
