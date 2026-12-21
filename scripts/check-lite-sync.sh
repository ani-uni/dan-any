#!/bin/sh
# 校验 Full ↔ Lite 同步契约：
#   1. scripts/packages-manifest.json 中的每个适配器都在 core/dan-any-lite 导入分发器中登记；
#   2. 每个 JSON 适配器在 JS 宿主路径（json_js.mbt）与 WASM/Native 字节路径（json_bytes_dispatch.mbt）双向对称登记；
#   3. 每个 canExport=true 适配器都在 core/dan-any-lite 导出分发器（exporters/dispatch.mbt）中登记；
#   4. weight-formula 插件 like_count_specs 的每个点赞信号键都在 core/dan-any-lite 中有对应提取；
#   5. Lite 中不存在已从 manifest 删除的孤儿适配器 ID；
#   6. 除非传 --static-only，否则校验已构建的 Lite 产物不落后于 core/dan-any-lite 与 bindings/lite 源码。
set -e
cd "$(dirname "$0")/.."

STATIC_ONLY=0
if [ "${1:-}" = "--static-only" ]; then
  STATIC_ONLY=1
fi

python3 -I - "$STATIC_ONLY" <<'PY'
import json
import re
import sys
from pathlib import Path

static_only = sys.argv[1] == "1"
root = Path(".")
manifest = json.loads((root / "scripts/packages-manifest.json").read_text(encoding="utf-8"))
adapters = manifest["adapters"]

def extract_fn_ids(path: Path, fn_name: str) -> set[str]:
    text = path.read_text(encoding="utf-8")
    m = re.search(rf"pub fn {re.escape(fn_name)}\b[\s\S]*?\n}}", text)
    if not m:
        return set()
    return set(re.findall(r'"(dan_any\.adapter\.[a-z0-9-]+)"', m.group(0)))

dispatch_path = root / "core/dan-any-lite/src/adapters/dispatch.mbt"
json_bytes_path = root / "core/dan-any-lite/src/adapters/json_bytes_dispatch.mbt"
json_js_path = root / "core/dan-any-lite/src/adapters/json_js.mbt"
export_dispatch_path = root / "core/dan-any-lite/src/exporters/dispatch.mbt"

manifest_ids = {a["id"] for a in adapters}
manifest_export_ids = {a["id"] for a in adapters if a.get("canExport")}
manifest_json_ids = {
    a["id"]
    for a in adapters
    if "application/json" in a.get("mimes", [])
}

lite_is_json_ids = extract_fn_ids(dispatch_path, "is_json_adapter")
lite_import_non_json_ids = extract_fn_ids(dispatch_path, "import_lite_bytes")
lite_json_bytes_ids = extract_fn_ids(json_bytes_path, "parse_json_bytes_native")
lite_json_js_ids = extract_fn_ids(json_js_path, "parse_json_object_js")
lite_export_ids = extract_fn_ids(export_dispatch_path, "export_lite")

lite_all_import_ids = lite_is_json_ids | lite_import_non_json_ids

fail = 0

def check_set(label: str, expected: set[str], actual: set[str]):
    global fail
    missing = sorted(expected - actual)
    extra = sorted(actual - expected)
    if missing:
        print(f"FAIL {label}: 缺少 {len(missing)} 个适配器 -> {missing}")
        fail = 1
    if extra:
        print(f"FAIL {label}: 存在未在 manifest 登记的孤儿适配器 -> {extra}")
        fail = 1

check_set("Lite 全量导入 (dispatch.mbt)", manifest_ids, lite_all_import_ids)
check_set("Lite JSON 判定 (is_json_adapter)", manifest_json_ids, lite_is_json_ids)
check_set("Lite JSON WASM/Native 字节扫描 (json_bytes_dispatch.mbt)", manifest_json_ids, lite_json_bytes_ids)
check_set("Lite JSON JS 宿主 FFI (json_js.mbt)", manifest_json_ids, lite_json_js_ids)
check_set("Lite 全量导出 (exporters/dispatch.mbt)", manifest_export_ids, lite_export_ids)

# 校验各适配器 weight_formula.mbt 声明的 like_count_specs 全部点赞键都在 Lite 适配器中被提取
wf_files = sorted(root.glob("adapters/*/*/src/*/weight_formula.mbt"))
like_specs = []
for wf_file in wf_files:
    wf_text = wf_file.read_text(encoding="utf-8")
    m_wf = re.search(r"like_count_specs:\s*\[([^\]]*)\]", wf_text)
    if m_wf:
        like_specs.extend(re.findall(r'\("[^"]+",\s*"([^"]+)"\)', m_wf.group(1)))
if not like_specs:
    print("FAIL Lite 点赞提取校验: 未从 adapters/*/*/src/*/weight_formula.mbt 解析到任何 like_count_specs")
    fail = 1
lite_adapters_corpus = "\n".join(
    p.read_text(encoding="utf-8")
    for p in (root / "core/dan-any-lite/src/adapters").glob("*.mbt")
)
for key in sorted(set(like_specs)):
    if f'"{key}"' not in lite_adapters_corpus:
        print(f"FAIL Lite 点赞提取缺失: adapter weight_formula like_count_specs 含键 {key!r}，但 core/dan-any-lite/src/adapters 中未找到")
        fail = 1

# 校验已构建的 Lite 产物是否过期（排除 *_test.mbt / *_wbtest.mbt 单测文件）
if not static_only:
    def is_prod_mbt(p: Path) -> bool:
        return not (p.name.endswith("_test.mbt") or p.name.endswith("_wbtest.mbt"))
    lite_src_files = [
        p for p in (
            list((root / "core/dan-any-lite/src").rglob("*.mbt"))
            + list((root / "bindings/lite/src").rglob("*.mbt"))
        )
        if is_prod_mbt(p)
    ]
    if lite_src_files:
        newest_src = max(p.stat().st_mtime for p in lite_src_files)
        artifacts = [
            root / "bindings/wasm/moonbit-dist/lite/dan-any-lite.gc.wasm",
            root / "bindings/wasm/moonbit-dist/lite/dan-any-lite.wasm",
            root / "bindings/js/moonbit-dist/lite/api.js",
        ]
        for art in artifacts:
            if art.exists() and art.stat().st_mtime + 1.0 < newest_src:
                print(f"FAIL 产物过期: {art} 早于 core/dan-any-lite 或 bindings/lite 源码，请先运行 ./scripts/build-npm.sh")
                fail = 1

if fail:
    raise SystemExit("lite sync check FAILED")
print(
    f"lite sync check PASSED ({len(manifest_ids)} import / {len(manifest_json_ids)} json / "
    f"{len(manifest_export_ids)} export / {len(set(like_specs))} like keys)"
)
PY
