#!/bin/sh
# 校验 npm exports manifest ↔ wrapper ↔ TS 入口 ↔ package.json exports 完全一致。
set -e
cd "$(dirname "$0")/.."

python3 -I - <<'PY'
import json
import subprocess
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
        "./lite": "./dist/lite.js",
        "./runtime": "./dist/runtime.js",
        "./package.json": "./package.json",
        "./gen/*": "./dist/gen/*",
    }
    if target == "wasm":
        exports["./init"] = "./dist/index.js"
    exports["./plugins/all"] = "./dist/exports/plugins/all/index.js"
    exports["./adapters/catalog"] = "./dist/exports/adapters/catalog/index.js"
    exports["./lazy"] = "./dist/exports/lazy/index.js"
    exports["./lite/all"] = "./dist/exports/lite/all/index.js"
    exports["./lite/adapters/all"] = "./dist/exports/lite/adapters/all/index.js"
    exports["./lite/plugins/all"] = "./dist/exports/lite/plugins/all/index.js"
    for p in paths:
        exports["./" + p] = "./dist/exports/" + p + "/index.js"
    for e in data["adapters"]:
        lp = "lite/" + e["npmPath"]
        exports["./" + lp] = "./dist/exports/" + lp + "/index.js"
    for name in ("analytics", "curation", "detaolu", "script-convert", "timeline", "transform", "watermark"):
        lp = "lite/plugins/" + name
        exports["./" + lp] = "./dist/exports/" + lp + "/index.js"
    check(pkg["exports"] == exports, f"bindings/{target}/package.json exports 与 manifest 不一致")

lite_standalone_wrappers = {"lite/plugins/script-convert", "lite/plugins/watermark"}
lite_ts_paths = (
    ["lite/" + e["npmPath"] for e in data["adapters"]]
    + ["lite/plugins/" + name for name in ("analytics", "curation", "detaolu", "script-convert", "timeline", "transform", "watermark")]
    + ["lite/all", "lite/adapters/all", "lite/plugins/all"]
)
ts_only_paths = {"plugins/all", "adapters/catalog", "lazy"} | (set(lite_ts_paths) - lite_standalone_wrappers)
for npm_path in paths + lite_ts_paths + ["plugins/all", "adapters/catalog", "lazy"]:
    for target in ("js", "wasm"):
        check(
            (root / "bindings" / "exports" / npm_path / "src" / "api" / "api.mbt").exists()
            if npm_path not in ts_only_paths else True,
            f"{npm_path}: 缺 MoonBit wrapper",
        )
        check(
            (root / "bindings" / target / "src" / "ts" / "exports" / npm_path / "index.ts").exists(),
            f"{target} {npm_path}: 缺 TS 入口",
        )

# 交叉校验 manifest 中每个 adapter 的 canExport / importOptions / exportOptions 与编译后的 CLI 清单一致。
cli_caps_raw = subprocess.check_output(
    ["moon", "run", "cli/src/main", "--", "adapter", "--list"],
    cwd=root,
    text=True,
)
cli_caps = {item["id"]: item for item in json.loads(cli_caps_raw)}
check(
    len(cli_caps) == len(data["adapters"]),
    f"CLI adapter --list 数量 {len(cli_caps)} != manifest {len(data['adapters'])}",
)

for entry in data["adapters"]:
    cid = entry["id"]
    cap = cli_caps.get(cid)
    check(cap is not None, f"CLI adapter --list 缺 {cid}")
    if cap is not None:
        check(entry["canExport"] == cap["can_export"], f"{cid}: manifest canExport 与 CLI 不一致")
        check(entry.get("importOptions") == cap["import_options"], f"{cid}: manifest importOptions 与 CLI 不一致")
        check(entry.get("exportOptions") == cap["export_options"], f"{cid}: manifest exportOptions 与 CLI 不一致")
        if not entry["canExport"]:
            check(entry.get("exportOptions", {}).get("fields") == [], f"{cid}: canExport=false 但 exportOptions.fields 非空")
    for target in ("js", "wasm"):
        text = (root / "bindings" / target / "src" / "ts" / "exports" / "adapters" / "catalog" / "index.ts").read_text(encoding="utf-8")
        check(entry["id"] in text, f"{target} adapters/catalog 缺 {entry['id']}")
        check(entry["npmPath"] in text, f"{target} adapters/catalog 缺 {entry['npmPath']}")

if fail:
    raise SystemExit("exports check FAILED")
print("exports check PASSED")

PY
