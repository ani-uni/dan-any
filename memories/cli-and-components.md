# CLI 与组件

## CLI

- 子包 `ani-uni/dan-any/cli/src/main`，`pkgtype(kind: "executable")` + `fn main raise`。
- 静态链接 `adapters/all` 全体注册表；命令 `detect`/`import`/`export`/`convert`；统一解析器负责解压识别。
- 构建：`./scripts/build-cli.sh` → `cli/dist/dan-any`。wasm 构建可用 `moon run --target wasm cli/src/main`。
- 包坐标：module `ani-uni/dan-any`，package `cli/src/main`。

## 组件（JS/WASM/WASM-GC）

- 主包 `bindings/{js,wasm,wasm-gc}` 只含协议 + core；adapter 作为独立组件：
  `bindings/components/<name>/src/component`（`foreign_library`）。
- 组件导出：`component_info` / `component_detect` / `component_import` / `component_export`。
- 发布形态：主包子路径 `@ani-uni/dan-any/components/<component>`（JS）、
  `@ani-uni/dan-any-wasm/components/<component>`（wasm）、
  `@ani-uni/dan-any-wasm-gc/components/<component>`（wasm-gc）；组件构建产物落在各包 `dist/components/`。
- 主包→组件 payload：`u32_be(id_len) ++ UTF-8(adapter_id) ++ input_bytes`。
- 主包 JS 导出：`dan_any_detect` / `dan_any_import` / `dan_any_call_component` /
  `dan_any_register_component`；WASM 用 7 个标量 ABI；wasm-gc 前缀 `dan_any_gc_`。
- 构建/校验：`./scripts/build-components.sh`、`./scripts/check-components.sh`。
