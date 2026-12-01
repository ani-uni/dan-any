# CLI 与绑定

## CLI

- 子包 `ani-uni/dan-any/cli/src/main`，`pkgtype(kind: "executable")` + `fn main raise`。
- 静态链接 `adapters/all` 全体注册表；命令 `detect`/`import`/`export`/`convert`；统一解析器负责解压识别。
- 构建：`./scripts/build-cli.sh` → `cli/dist/dan-any`。wasm 构建可用 `moon run --target wasm cli/src/main`。
- 包坐标：module `ani-uni/dan-any`，package `cli/src/main`。

## 组件与子路径

- 主包不内置 adapter；组件由宿主通过 `register_component` 注入（4 函数：`component_info/detect/import/export`）。
- 每个 adapter 格式包由 `scripts/generate-exports.py` 自动生成薄包装到 `bindings/exports/<platform>/<format>/src/api/`（不入库）。
- npm 干净子路径：`./core/<name>` / `./adapters/<platform>/<format>` / `./plugins/<name>` /
  `./adapters/all` / `./gen/*`；MoonBit 产物在 `moonbit-dist/`，vp 产物在 `dist/`。
- 旧的 `bindings/components` PoC 与 `build-components.sh`/`check-components.sh` 已删除（被 `bindings/exports` 取代）。
- 主包→组件 payload：`u32_be(id_len) ++ UTF-8(adapter_id) ++ input_bytes`。
- 主包 JS 导出：`dan_any_detect` / `dan_any_import` / `dan_any_call_component` /
  `dan_any_register_component`；WASM 用 7 个标量 ABI；wasm-gc 源码保留在 `bindings/wasm-gc/src/api`。
