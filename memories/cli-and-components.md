# CLI 与绑定

## CLI

- 子包 `ani-uni/dan-any/v3/cli/src/main`，`pkgtype(kind: "executable")` + `fn main raise`。
- 静态链接 `adapters/all` 全体注册表与全部内置插件；11 个子命令：
  `detect` / `import` / `export` / `convert` / `merge` / `validate` / `summary` /
  `project` / `split` / `plugin` / `adapter`。统一解析器负责解压识别。`adapter --list` 输出全部内置适配器与
  `import_options` / `export_options`（`snake_case` 字段 + 平台别名）JSON 清单，与 `scripts/packages-manifest.json`
  及双包 `./adapters/catalog` 由 `scripts/check-exports.sh` 交叉校验防漂移。
- 输出默认是 stdout 原始字节，`-o` 指定文件，`--hex` 输出十六进制文本；因此可 Unix 管道组合
  （`import ... | export ...`）。`detect --group` 按给定 adapter 列表保序检测。
- 统一组件传参：`import` / `export` 支持 `--config <binpb>` 与可重复 `--param key=value`，`convert` 区分
  `--from-config` / `--from-param` 与 `--to-config` / `--to-param`；值以 `@filepath` 读取原始字节（支持 WAL
  等非文本关联数据，`@@` 转义字面 `@`）。由 `adapters/all` 的 `encode_import_params` / `encode_export_params`
  按方向路由到 `AssOptions` 或 `AdapterImportOptions` / `AdapterExportOptions`（`media_id` 含各平台常用别名）。
- 测试文件是白盒 `cli_wbtest.mbt`（同包直接调用，不带 `@main.` 前缀）；主包若用黑盒 `_test.mbt`
  会触发 moon 的 blackbox-only 测试输入告警。
- 构建：`./scripts/build-cli.sh` → `cli/dist/dan-any`。包坐标：module `ani-uni/dan-any/v3`，package `cli/src/main`。

## 组件与子路径

- 主包不内置 adapter；组件由宿主通过注册函数注入（`component_info/detect/import/export` 及
  `component_import_with_config/component_export_with_config/component_export_job_with_config`；原有无 config
  导出名保留签名兼容直接调用）。组件回调签名 `(payload, seed, config) -> Bytes?`，ABI 经
  `ComponentCallRequest.config` 与 `WholeImportConfig.adapter_config` 按次透传（并发安全）。
  client 侧用 `client.use(...)` 有状态注册：适配器组件从 `component_info()` 自动推导 id 与平台/载体，
  之后调用不必再传 `adapters`，也无需知道导出 transformer 的 id；**插件组件不导出 `component_info()`，
  经 `client.use()` 注册插件必须传 `{ id: plugin.PLUGIN_ID, component: plugin.component }`**
  （否则落入 `dan_any.plugin.anonymous`，调 `client.plugin(PLUGIN_ID, ...)` 报 `unknown component`）。
- 每个 adapter/plugin 子包由 `scripts/generate-exports.py` 自动生成薄包装，子包清单与元数据
  来自 `scripts/packages-manifest.json`（单一来源）；TS 入口由 `scripts/generate-export-ts.py` 生成。
- npm 干净子路径：`./core/<name>` / `./adapters/<platform>/<format>` / `./plugins/<name>` /
  `./plugins/all` / `./adapters/all` / `./adapters/catalog` / `./gen/*`；`./adapters/catalog`
  由 `scripts/packages-manifest.json` 生成。`./adapters/all` 只是可用性标记，不导出注册表数组。
- WASM npm 包只发布 `full` 组合包：ABI 分发 + 全部组件薄包装链成一个模块，对外是 7 个标量 ABI，
  分 wasm-gc 与线性内存两个文件。内置组件已在 `full` 里，零样板：`await createClient()` 后直接
  `client.convert(file, { to: "ddplay-json" })`；不支持宿主自定义组件与宿主 `byteStore`。
- 进度是统一状态（`proto/dan_any/v3/progress.proto`）：`core/.../progress` 一份状态，JS 回调与
  WASM 快照同源。`Request.want_progress` 决定响应是否带 `progress_state`（裸 ABI 不带，保持逐字节可比）。
  长调用分片用 `job_budget_units` 与 `JobStart` / `JobStep` / `JobAbort`（`JobStart.target` 为 `oneof`），
  适配器提供 `<Transformer>ExportSession`、插件提供 `<Stem>PluginSession`，生成器从 `.mbti` 自动发现并导出
  `component_export_job/step/abort` / `component_call_job/step/abort`。可分片组件与 analytics
  （heatmap/find_peak/content_stats/field_stats/daily_heatmap）、detaolu（run/similar）按
  `progressStepUnits` 让出；其余插件方法保持单次。detect 也有统一进度（DETECT/STEPS：已测试/待尝试 +
  当前适配器 id），命中判定用适配器的 `<id>:detect`，命中后 `import` 只解析一次。
- 主包 JS 导出：`dan_any_detect` / `dan_any_import` / `dan_any_call_component` /
  `dan_any_register_component`；WASM 用 7 个标量 ABI（纯核心 `bindings/wasm/src/abi` 仅供仓库内测试，
  发布的是 `full`）；wasm-gc 源码保留在 `bindings/wasm-gc/src/api`。
