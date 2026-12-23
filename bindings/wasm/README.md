# @ani-uni/dan-any（WASM）

dan-any v3 的 WebAssembly 绑定：主入口内置 `full` 组合包（核心 + 全部 38 个内置适配器与 10 个插件），**零注册样板**；同时提供完全隔离的 `./lite` 实时轻量入口（`dan-any-lite.{gc.,}wasm`，零 Protobuf 依赖）。初始化是异步的，之后与 JS 包 `@dan-uni/dan-any` 使用完全相同的 Client API、错误类型 `DanAnyError` 与交换类型 `DanmakuBundle`。

## 安装与使用

```sh
pnpm add @ani-uni/dan-any
```

```js
import { createClient, ready } from "@ani-uni/dan-any";

const client = await createClient(); // 异步初始化 wasm（自动选择 wasm-gc / wasm）
await ready; // 若仅调用子路径同步函数，可直接等待 ready

// 零样板：内置适配器与插件均已就绪，可写完整 ID 或裸 slug
const { bytes, bundle } = await client.convert(file, { to: "ddplay-json" });
```

- `detect` / `import` / `importBytes` / `export` / `convert` / `merge` / `mergeBytes` / `batchSummary` / `projectBatch` / `splitBatch` / `validate` / `plugin` / `runPipeline` 与 JS 包同形。
- `runPipeline(bundle, steps, options)` 在单次 ABI 穿越内按序执行多插件步骤，支持 `digestMode: "once_at_end" | "skip_for_view" | "every_step"`，返回 `{ bundle, stepReports }`。
- `BinaryInput` 接受 `string` / `File` / `Blob` / `ArrayBuffer` / `ArrayBufferView` / `Uint8Array`。
- **Vite 8 零配置**：`createClient()` 不传参数即可，`.wasm` 作为依赖资源自动输出带 hash 的文件，无需手动复制到 `public/`。
- **Node（≥ 20.16 / 22.3）零配置**：直接从包目录读取 `.wasm`。
- **自定义模块来源**：`createClient({ wasm })` 接受 `ArrayBuffer` / `Uint8Array` / `Response`（或其 Promise），不读文件路径；适用于 Deno（无全局 `process` 且 `fetch` 不支持 `file://`）及把 `node_modules` 打进单文件的 SSR 部署。

### `target`

`createClient({ target })` 支持 `"auto"`（默认）、`"wasm-gc"`、`"wasm"`：

| 目标                  | 文件                                     | 原始 / Gzip 体积      | 说明                                                           |
| --------------------- | ---------------------------------------- | --------------------- | -------------------------------------------------------------- |
| `wasm-gc`             | `moonbit-dist/full/dan-any-full.gc.wasm` | 2,162.7 / 777.6 KiB   | 需 Chrome 119 / Firefox 120 / Safari 18.4 / Node 22+           |
| `wasm`                | `moonbit-dist/full/dan-any-full.wasm`    | 2,761.3 / 1,102.8 KiB | 线性内存，兼容更早的运行环境                                   |
| `wasm-gc`（`./lite`） | `moonbit-dist/lite/dan-any-lite.gc.wasm` | 375.0 / 144.5 KiB     | 实时轻量引擎，全 38 适配器 + 35 导出器 + 轻量插件，零 Protobuf |
| `wasm`（`./lite`）    | `moonbit-dist/lite/dan-any-lite.wasm`    | 463.0 / 195.4 KiB     | 实时轻量引擎线性内存回退                                       |

`"auto"` 按宿主能力选择，不支持 `wasm-gc` 时自动回退 `wasm`；显式指定时不回退。两个 `.wasm` 按需加载，只拉取选中的一份。根入口同时导出运行时探测与语义摘要工具（`detectRuntimeProfile` / `selectRecommendedBackend` / `detectWasmCapability` / `supportsWasmGc` / `isMemoryUnderPressure`、`computeContentDigest` / `fillBundleDigests`，同步导出于 `./core/digest`）。性能对比见仓库根 [README.md](../../README.md)。

### `ready`

`Promise<void>`，根入口与每个子路径都导出。惰性加载：首次被 `await` / `.then` / `Promise.all` 时才触发初始化，之后复用同一 Promise；仅 `import` 模块不发起加载。

子路径中的同步函数（`info` / `exportBytes` / `runPlugin` / `pluginCall` / `callPlugin` / `extractDedupeKeys` / `filterByKeys`）调用前须先 `await ready`；`detect` / `import` / `importBytes` / `convert` 内部自动等待。

### Vite 6 / 7 开发模式

生产构建可直接使用；开发模式下依赖预打包会改写 `.wasm` URL 导致 dev server 返回 `index.html`，在 `vite.config` 中排除本包即可：

```js
optimizeDeps: { exclude: ["@ani-uni/dan-any"] },
```

## 与 JS 包的能力边界

WASM 执行中无法回调宿主，相比 JS 包 `@dan-uni/dan-any` 有以下边界：

- **不支持宿主自定义组件**：全部内置适配器与插件已在 `full` 中，`client.use()` 与各类 register 函数为空操作；调用未内置组件会报错并提示改用 JS 包。
- **不支持宿主 `byteStore`**：`createStream` 支持逐块 `push` / `finish` / `pull` / `close`，但传 `byteStore` 会在创建流时报错。
- **统一进度与协同让出**：每次 ABI 响应均带回 `ProgressState` 快照，通过 `client.progress()` 读取或 `client.onProgress(cb)` 订阅；`detect` 的 `processed / total` 为「已测试 / 待尝试」适配器数（走 `<id>:detect`，缺失时由客户端回退试导入）；全部适配器导出、`merge` 与 `analytics` / `detaolu` 的主要方法在传 `onProgress` 时按 `progressStepUnits`（缺省 `"auto"`）分片让出，不传 `onProgress` 则单次调用完成且产物逐字节一致。

## 环境注入

默认实例加载时自动采集宿主时区（`TZ` 来自 `Intl`，`TZ_OFFSET_SECONDS` 来自 `Date` 当前偏移）并注入 wasm。可通过 `createClient({ env })` 补充或覆盖（如 `TZIF_ID` / `TZIF_BYTES`），`autoEnv: false` 关闭当前 client 的自动注入，构造后可用 `client.setEnv(entries)` 更新；实例池用 `envRequest: encodeEnvRequest(entries)` 为每个新实例注入同一份快照。

> 固定偏移不反映历史夏令时；需要精确历史本地日历日请提供 TZif 字节。

## 实时轻量入口（`./lite`）

`@ani-uni/dan-any/lite` 加载独立的 `moonbit-dist/lite/dan-any-lite.{gc.,}wasm`（不拉入 `dan-any-full` 或 `@bufbuild/protobuf`），内置全 38 个适配器的零 DOM 字节扫描器、全 35 个格式导出器与 `DLT2` 零拷贝列式二进制协议（`LITE_ABI_VERSION = 2`）：

```js
import { createLiteClient } from "@ani-uni/dan-any/lite";

const lite = await createLiteClient(); // 异步加载 wasm，返回与 JS 包同构的同步 LiteClient
const cols = lite.importColumns(rawBytes, "tencent-json"); // 零拷贝 TypedArray 视图
const { records } = lite.plugin("script-convert", "apply", { direction: "simplified" }, cols);
const xml = lite.exportText(records, "bili-xml");
const direct = lite.convertText(rawBytes, { from: "tencent-json", to: "bili-xml" });
```

- 支持 `{ target: "auto" | "wasm-gc" | "wasm" }` 选项；`createLiteClient()` 与 Full 共用 `dan_any.adapter.*` / `dan_any.plugin.*` ID（支持全 ID 与裸 slug），提供 `detect` / `import` / `importObject` / `importColumns` / `importChunked` / `export` / `exportText` / `convert` / `convertText` / `process` / `plugin` / `runPipeline`；原有全部扁平异步函数继续保留。
- 内置 `processLite[WithReport]`（时间轴分段/OpenCC 标准字形与正字消歧+可选 `regional` 地区词/真正则+白名单+强制规则+点赞过滤/滑动窗+分桶+连续微容差+相似度去重/点赞角标/采样折叠染色/水印）、`analyticsLite`（`heatmapLite` / `findPeakLite` / `contentStatsLite` / `fieldStatsLite` / `dailyHeatmapLite`）、`convertScriptLite` / `convertScriptTextLite`、`alignBatchesLite` / `alignAndMergeLite` / `curateLite`、`verifyWatermarkLite` / `stripWatermarkLite` 与一步 `transcodeLite(..., { process })`。
- 统一模型新增 `sourceTag` 与 `flags`（含 `LITE_FLAG_LOSSY_REIMPORT`）；`placement` 采用与 Full 对齐的 `1=SCROLL_RTL / 2=SCROLL_LTR / 3=TOP / 4=BOTTOM`；Lite 导出默认注入 `DANANY|1|...|lite|...` 独立标记条目（`lossyMarker: false` 可关闭），导入遇到合法标记自动剥离并打标，遇到损坏标记默认拒收（`allowLossyReimport: true` 显式放行）。
- Vite 构建仅引用 `./lite` 时只会输出两个 `dan-any-lite*.wasm` 资源，不会打包 `dan-any-full` 或 `@bufbuild/protobuf`。

## 子路径与配置传参

`./lite`、`./lite/adapters/<platform>/<format>`、`./lite/adapters/all`、`./lite/plugins/<name>`、`./lite/plugins/all`、`./lite/all`、`./runtime`、`./core/*`、`./adapters/<platform>/<format>`、`./adapters/catalog`、`./adapters/all`、`./lazy`、`./plugins/<name>`、`./plugins/all`、`./gen/*`，导出名与 JS 包同名子路径一致，底层均通过 `full`（或 `./lite` 的独立轻包，`./runtime` 零外部/WASM 依赖）执行。子路径导出的 `component` 对象也可注册到 JS 包的 client（由 JS 核心编排、WASM 执行计算）。

- 主入口同形导出 `ass`（`dan_any/v3/ass_pb`，含 `referenceHeight` 基准画布高度自适应缩放）、`adapterOptions`（`dan_any/v3/adapter_options_pb`）与 `transform`（`dan_any/v3/transform_pb`）；`client.import` / `client.importBytes`（`options.config`）、`client.export`（`options.config`）与 `client.convert`（`importConfig` / `exportConfig`）按次传入编码后的 `Uint8Array`，与 JS 包产物逐字节一致。`client.detect` 自动执行压缩流预解压与 UTF-8/UTF-16 文本编码归一化。
- `./adapters/catalog` 同形导出 `adapterCatalog`（含 `shortFormat` / `payloadKind` / `primaryExtension` / `primaryMime` 与每个适配器的 `importOptions` / `exportOptions` 能力声明：`schema`、`fields`（`snake_case`）与可选 `aliases`）、`pluginCatalog`、`FORMAT_ALIASES` 与 `resolveAdapterEntry`。
- `./lazy` 同形导出 `loadAdapter` / `loadPlugin` / `selectAdapterIdsForFilename` 与 `ADAPTER_LOADERS` / `PLUGIN_LOADERS`。
- `./adapters/generic/ass` 的 `exportBytes(bundle, config?)` 同时接受 `Uint8Array` 或 `AssOptionsInit`；其余适配器子路径的 `importBytes` / `exportBytes` 同时接受 `Uint8Array` 或 `AdapterImportOptionsInit` / `AdapterExportOptionsInit`。

## 非 JS 宿主（标量 ABI）

`moonbit-dist/full/*.wasm` 导出 9 个标量函数（含向后兼容的 4 字节批量读写）并内置全部适配器、插件与 `core/processing` 工具。Rust / Go / Python 等非 JS 宿主可直接加载 `.wasm`，用 protobuf 编码的 `Request` / `Response` 驱动全部 op：

| 函数                       | 签名                            | 说明                                                         |
| -------------------------- | ------------------------------- | ------------------------------------------------------------ |
| `dan_any_abi_version`      | `() -> Int32`                   | ABI 版本（当前 `1`）                                         |
| `dan_any_alloc`            | `(len: Int32) -> Int32`         | 分配输入缓冲，返回容量；`len < 0` 返回 `0`                   |
| `dan_any_input_write_byte` | `(offset, byte: Int32) -> Unit` | 写输入缓冲单字节；越界忽略                                   |
| `dan_any_input_write_u32`  | `(offset, word: Int32) -> Unit` | 写输入缓冲 4 字节小端整数（批量加速）；越界忽略              |
| `dan_any_process`          | `(input_len: Int32) -> Int32`   | 执行 Request，Response 写入输出缓冲；`0`=成功，`-1`=传输失败 |
| `dan_any_result_len`       | `() -> Int32`                   | 输出缓冲字节长度                                             |
| `dan_any_result_read_byte` | `(offset: Int32) -> Int32`      | 读输出字节（`0..255`）；越界返回 `-1`                        |
| `dan_any_result_read_u32`  | `(offset: Int32) -> Int32`      | 读输出 4 字节小端整数（批量加速）；越界返回 `0`              |
| `dan_any_release`          | `() -> Unit`                    | 释放输入/输出缓冲                                            |

> `moonbit-dist/lite/*.wasm` 采用对称的 9 函数轻量标量 ABI（`lite_abi_version` / `lite_alloc` / `lite_write_byte` / `lite_write_u32` / `lite_process` / `lite_out_len` / `lite_read_byte` / `lite_read_u32` / `lite_release`），以紧凑帧格式与 `DLT2` 列式二进制交互（`LITE_ABI_VERSION = 2`），不依赖 Protobuf。

调用生命周期：`dan_any_release` → `dan_any_alloc(n)` → `input_write_byte(0..n-1)` → `dan_any_process(n)` → `result_len` / `result_read_byte` → `dan_any_release`。空 Response（0 字节）是合法的全默认 protobuf 编码，不得当作传输失败。

### 状态码与 ABI 协议

- `Response.status` 为非负枚举 `AbiStatus`（`proto/dan_any/abi/v1/abi.proto`）：`0=OK`、`1=VALIDATION_ISSUES`、`2=IN_PROGRESS`、`3=REQUEST_DECODE_ERROR`、`4=BUNDLE_DECODE_ERROR`、`5=UNSUPPORTED_OP`、`6=INTERNAL_ERROR`、`7=CONVERT_ERROR`。
- `Request.payload` 为 `oneof`：`echo` / `validate` / `componentCall`（支持 `config` 字段按次传递组件配置）/ `mergeBundles` / `batchSummary` / `batchProject` / `splitBatch` / `importOpen`（`WholeImportConfig.adapter_config`）/ `importPush` / `importFinish` / `importPull` / `importClose` / `streamOpen` / `streamPush` / `streamFinish` / `streamPull` / `streamClose` / `streamSetStore` / `jobStart` / `jobStep` / `jobAbort` / `envSet` / `progressRegister` / `progressQuery` / `normalizeInput`。
- `jobStart.target` 同样为 `oneof`（`componentCall` / `merge` / `importFinish`），对应 `JobStart` / `JobStep` / `JobAbort` 三段式可分片作业；进度结构见 `proto/dan_any/v3/progress.proto`。
- `batchSummary` / `batchProject` / `splitBatch` 在 wire 层直接扫描与切片，不解码 `DanmakuBundle`。
