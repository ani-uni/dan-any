#!/bin/sh
# 发布 CLI 依赖链到 Mooncakes（按拓扑序），使发布后可：
#   moonx ani-uni/dan-any-cli/main@<version> detect|import|export ...
# 默认 dry-run 校验；实际发布需登录 Mooncakes 并传 --yes。
set -e
cd "$(dirname "$0")/.."

MODE="${1:---dry-run}"
case "$MODE" in
  --dry-run) FLAGS="--dry-run" ;;
  --yes) FLAGS="" ;;
  *) echo "usage: $0 [--dry-run|--yes]" >&2; exit 2 ;;
esac

MODULES="
generated/dan-any-proto
core/dan-any-core
utils/adapter-common
adapters/bili/common
adapters/bili/xml
adapters/bili/pb
adapters/danuni/common
adapters/danuni/v2-json
adapters/danuni/v2-pb
adapters/danuni/v3-bundle
cli
"

for m in $MODULES; do
  echo "== publish $m =="
  moon -C "$m" publish $FLAGS
done

echo
echo "发布完成后使用："
echo "  moonx ani-uni/dan-any-cli/main@0.1.0 detect <file>"
echo "  moonx ani-uni/dan-any-cli/main@0.1.0 import <file> -o out.binpb"
echo "  moonx ani-uni/dan-any-cli/main@0.1.0 export out.binpb --adapter dan_any.adapter.bili-xml -o out.xml"
