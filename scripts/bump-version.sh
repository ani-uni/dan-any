#!/bin/sh
# 用法: ./scripts/bump-version.sh <x.y.z>
# 以 moon.mod 的 version 为唯一来源，把版本号同步到所有发布位点。
set -e
cd "$(dirname "$0")/.."

NEW="$1"
[ -n "$NEW" ] || { echo "usage: $0 <x.y.z>" >&2; exit 2; }
printf '%s\n' "$NEW" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.]+)?$' \
  || { echo "invalid version: $NEW" >&2; exit 2; }

OLD=$(./scripts/version.sh)
if [ "$OLD" = "$NEW" ]; then
  echo "version already $NEW"
  exit 0
fi

CLIENT=core/dan-any-core/src/dan_any/client.mbt
LITE_CLIENT=core/dan-any-lite/src/exporters/dispatch.mbt
for f in moon.mod "$CLIENT" "$LITE_CLIENT" bindings/js/package.json bindings/wasm/package.json; do
  [ -f "$f" ] || { echo "missing file: $f" >&2; exit 1; }
done

echo "bump $OLD -> $NEW"

sedi() {
  if sed --version >/dev/null 2>&1; then
    sed -i -E "$1" "$2"
  else
    sed -i '' -E "$1" "$2"
  fi
}

sedi "s/^version = \".*\"\$/version = \"$NEW\"/" moon.mod
sedi "s/^(pub const CLIENT_VERSION : String = \").*(\")\$/\1$NEW\2/" "$CLIENT"
sedi "s/^(pub const LITE_CLIENT_VERSION : String = \").*(\")\$/\1$NEW\2/" "$LITE_CLIENT"
sedi "s/^  \"version\": \".*\",\$/  \"version\": \"$NEW\",/" bindings/js/package.json
sedi "s/^  \"version\": \".*\",\$/  \"version\": \"$NEW\",/" bindings/wasm/package.json

echo "synced: moon.mod, $CLIENT, $LITE_CLIENT, bindings/js/package.json, bindings/wasm/package.json"
