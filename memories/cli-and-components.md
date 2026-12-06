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
  `./plugins/all` / `./adapters/all` / `./gen/*`；JS 的 MoonBit 产物在 `bindings/js/moonbit-dist/`，
  vp 产物在 `dist/`。
- WASM npm 包只发布 `full` 组合包（`bindings/exports/full`，由 `generate-exports.py` 生成）：
  ABI 分发 + 全部组件薄包装链成一个模块，对外仍是 7 个标量 ABI，分 wasm-gc 与线性内存两个文件。
  内置组件分两张表：分发表只放 JS 宿主注册全部子路径 `component` 后会得到的 key（适配器 id、
  `<id>:detect`、transformer id、插件 id）；npm 路径 key（`npm:<子路径>` 及其 `:detect`/`:export`/`:info`）、
  `<id>:info` 与 `core/processing` 工具在 `full` 自己的辅助表里——分发会把组件表的每个 key 当成适配器
  自动注册，info 这类 key 进去会成为对任何输入都命中的假适配器。
- WASM 包不能在执行中回调宿主：不支持宿主自定义组件与宿主 `byteStore`。
- 进度是统一状态（`proto/dan_any/abi/v1/progress.proto`）：`core/.../progress` 一份状态，JS 回调与
  WASM 快照同源。`Request.want_progress` 决定响应是否带 `progress_state`（裸 ABI 不带，保持逐字节可比）；
  流式会话按 OPEN/PUSH/FINISH/PULL 推进阶段。长调用可分片：`job_budget_units` + `OP_JOB_STEP`/`OP_JOB_ABORT`，
  适配器提供 `<Transformer>ExportSession`、插件提供 `<Stem>PluginSession`，生成器从 `.mbti` 自动发现并导出
  `component_export_job/step/abort` / `component_call_job/step/abort`。全部 29 个导出器与 analytics
  （heatmap/find_peak/content_stats/field_stats/daily_heatmap）、detaolu（run/similar）可分片；其余插件方法保持单次。
  detect 也有统一进度（DETECT/STEPS：已测试/待尝试 + 当前适配器 id）：核心 `detect_candidates` 与客户端
  `detect` 编排各写一份；命中判定收紧为「解析出记录数 > 0」（组件失败返回空字节不等于空批次）。
- 旧的 `bindings/components` PoC 与 `build-components.sh`/`check-components.sh` 已删除（被 `bindings/exports` 取代）。
- 主包→组件 payload：`u32_be(id_len) ++ UTF-8(adapter_id) ++ input_bytes`。
- 主包 JS 导出：`dan_any_detect` / `dan_any_import` / `dan_any_call_component` /
  `dan_any_register_component`；WASM 用 7 个标量 ABI（纯核心 `bindings/wasm/src/abi` 仅供仓库内测试，
  发布的是 `full`）；wasm-gc 源码保留在 `bindings/wasm-gc/src/api`。
