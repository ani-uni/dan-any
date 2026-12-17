#!/bin/sh
# 校验 npm exports manifest ↔ wrapper ↔ TS 入口 ↔ package.json exports 完全一致。
set -e
cd "$(dirname "$0")/.."

python3 -I - <<'PY'
import json
import sys
from pathlib import Path

root = Path(".")
data = json.loads((root / "scripts/packages-manifest.json").read_text(encoding="utf-8"))
paths = (
    [e["npmPath"] for e in data["core"]]
    + [e["npmPath"] for e in data["plugins"]]
    + [data["adaptersAll"]["npmPath"]]
    + [e["npmPath"] for e in data["adapters"]]
)
fail = 0

def check(cond, msg):
    global fail
    if not cond:
        print("FAIL", msg)
        fail = 1

for target in ("js", "wasm"):
    pkg = json.loads((root / "bindings" / target / "package.json").read_text(encoding="utf-8"))
    exports = {
        ".": "./dist/index.js",
        "./package.json": "./package.json",
        "./gen/*": "./dist/gen/*",
    }
    if target == "wasm":
        exports["./init"] = "./dist/index.js"
    exports["./plugins/all"] = "./dist/exports/plugins/all/index.js"
    exports["./adapters/catalog"] = "./dist/exports/adapters/catalog/index.js"
    for p in paths:
        exports["./" + p] = "./dist/exports/" + p + "/index.js"
    check(pkg["exports"] == exports, f"bindings/{target}/package.json exports 与 manifest 不一致")

for npm_path in paths + ["plugins/all", "adapters/catalog"]:
    for target in ("js", "wasm"):
        check(
            (root / "bindings" / "exports" / npm_path / "src" / "api" / "api.mbt").exists()
            if npm_path not in ("plugins/all", "adapters/catalog") else True,
            f"{npm_path}: 缺 MoonBit wrapper",
        )
        check(
            (root / "bindings" / target / "src" / "ts" / "exports" / npm_path / "index.ts").exists(),
            f"{target} {npm_path}: 缺 TS 入口",
        )

for entry in data["adapters"]:
    for target in ("js", "wasm"):
        text = (root / "bindings" / target / "src" / "ts" / "exports" / "adapters" / "catalog" / "index.ts").read_text(encoding="utf-8")
        check(entry["id"] in text, f"{target} adapters/catalog 缺 {entry['id']}")
        check(entry["npmPath"] in text, f"{target} adapters/catalog 缺 {entry['npmPath']}")

if fail:
    raise SystemExit("exports check FAILED")
print("exports check PASSED")

PY
