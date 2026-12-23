# @dan-uni/dan-any（JS）

dan-any v3 的 JavaScript 绑定：面向需要按需加载单适配器、注册自定义组件或注入宿主 `byteStore` 的场景。提供 TypeScript 友好对象 API，与 WASM 包 `@ani-uni/dan-any` 共用同一 Client 接口与错误类型 `DanAnyError`。

## 安装与使用

```sh
pnpm add @dan-uni/dan-any
```

主入口不内置任何适配器；用 `client.use(...)` 注册所需组件即可，之后调用 `detect` / `import` / `export` / `convert` 无需再传 `adapters`：

```js
import { createClient } from "@dan-uni/dan-any";
import * as biliXml from "@dan-uni/dan-any/adapters/bili/xml";
import * as ddplay from "@dan-uni/dan-any/adapters/ddplay/json";
import * as analytics from "@dan-uni/dan-any/plugins/analytics";

const client = createClient();
client.use([
  biliXml.component,
  ddplay.component,
  { id: analytics.PLUGIN_ID, component: analytics.component },
]);

const bundle = await client.import(input, "dan_any.adapter.bili-xml", { codecHint: "none" });
const out = client.export(bundle, "dan_any.adapter.ddplay-json");
const result = await client.convert(input, { from: "bili-xml", to: "ddplay-json" });
```

- **注册规则**：适配器组件自带 `component_info()`，`client.use(adapter.component)` 自动推导 ID 与平台/载体，一次性注册 detect / import / export 能力；插件组件无 `component_info`，须用 `{ id: plugin.PLUGIN_ID, component: plugin.component }` 传入。`use()` 返回 client 本身，支持链式调用。底层注册接口 `registerAdapter` / `registerPlugin` / `registerComponentModule` / `registerPluginModule` / `registerAdapterComponent` 仍保留。
- **输入类型**：`BinaryInput` 接受 `string` / `File` / `Blob` / `ArrayBuffer` / `ArrayBufferView` / `Uint8Array`（`File` 的文件名参与格式识别收窄；拒绝普通对象以避免静默 `JSON.stringify`）。
- **交换类型与错误**：交换类型为 `dan_any.v3.DanmakuBundle`（字节或解码对象）。失败统一抛 `DanAnyError`，其 `code` 为 ABI 状态码、插件状态码或 `"INVALID_INPUT"` / `"UNSUPPORTED"` / `"NOT_REGISTERED"`，附带 `phase` 与 `details`。
- **`ready` 兼容性**：JS 包无需异步初始化，`createClient()` 同步返回；根入口与每个子路径仍导出已完成的 `ready: Promise<void>`，便于与 WASM 包 `@ani-uni/dan-any` 共用 `await ready` / `await createClient()` 写法。

## 能力总览

主入口提供：

- **解析与转换**：`detect` / `import` / `importBytes` / `convert`（异步，支持原生 `File`/`Blob`）、`export`、`validate`
- **字节级批处理（零解码）**：`batchSummary` / `projectBatch` / `splitBatch`（在 core wire 层直接扫描与切片，不解码为 JS 对象）
- **合并与插件**：`merge` / `mergeBytes`、`plugin`、`runPipeline`（单次 ABI 穿越多插件管线，支持末尾统一重算或跳过展示视图 Digest）
- **流式与状态**：`createStream`、`setEnv`、`progress` / `onProgress`、`use` 与底层注册函数、`abiVersion` / `process`（底层 ABI v1 二进制通道）及所有 protobuf schema

`runPipeline(bundle, steps, options)` 接受 `{ pluginId, method, config? }` 步骤数组，`options.digestMode` 可选 `"once_at_end"` / `"skip_for_view"` / `"every_step"`，返回 `{ bundle, stepReports }`。

### 字节路径与合并

`importBytes` 与 `import` 共用同一导入会话，只跳过最后的 `DanmakuBundle` 解码；`mergeBytes` 与 `merge` 共用去重与分片进度逻辑。处理大批量弹幕时保持 `Uint8Array` 可避免 JS 堆物化大量记录对象：

```js
const bytes = await client.importBytes(file, "bili-xml");
const summary = client.batchSummary(bytes, { include: ["position", "authors"] });
const recordsOnly = client.projectBatch(bytes, { topLevelFields: [1] });
const chunks = client.splitBatch(bytes, { recordsPerChunk: 3000 });
const merged = client.mergeBytes([bytesA, bytesB], { dedupe: true });
```

### 进度与分片让出

进度与 WASM 包共用 `dan_any.v3.ProgressState`（`proto/dan_any/v3/progress.proto`）：

- `client.progress()` 读取最近快照，`client.onProgress(cb)` 监听进度更新；`detect` / `import` / `export` / `convert` / `merge` / `plugin` 均支持传入 `onProgress`。
- `detect` 的 `processed / total` 为「已测试 / 待尝试」适配器数，`state.componentId` 为当前适配器；命中走适配器的 `<id>:detect`（与 core `detect_all` 同口径），命中后 `import` 只解析一次；detect 组件缺失时由客户端回退到试导入。
- 可分片导出、`merge` 及可分片插件（`analytics` / `detaolu` 的主要方法）在传 `onProgress` 时按 `progressStepUnits`（缺省 `"auto"`，大批次自动放大步长）分片让出；不传 `onProgress` 时单次调用完成，无额外开销。

### 子路径与配置传参

可用子路径：`./lite`、`./lite/adapters/<platform>/<format>`、`./lite/adapters/all`、`./lite/plugins/<name>`、`./lite/plugins/all`、`./lite/all`、`./runtime`、`./core/*`、`./adapters/<platform>/<format>`、`./adapters/catalog`、`./adapters/all`、`./lazy`、`./plugins/<name>`、`./plugins/all`、`./gen/*`。

- **按次配置（并发安全）**：主入口导出 `ass`（`AssOptionsSchema` / `AssFontSizeMode`，含 `referenceHeight` 基准画布高度自适应缩放）、`adapterOptions`（`AdapterImportOptionsSchema` 含 `allowLossyReimport` / `AdapterExportOptionsSchema` 含 `ExportEmbedMode` `EMBED`/`LOSSY`/`NONE`、`lossyMarker`、`biliXmlLegacyP8`、`ddplayEmitColorV2`）与 `transform`（`TransformConfigSchema` / `ColorTransformMode`）。`client.import` / `client.importBytes`（`options.config`）、`client.export`（`options.config`）与 `client.convert`（`importConfig` / `exportConfig`）均按次传入编码后的 protobuf `Uint8Array`。`client.detect` 与 `client.import` 均自动执行压缩流预解压（gzip/zlib/deflate/brotli）及 UTF-8 BOM / UTF-16LE/BE 文本编码归一化；合法 0 字节 Protobuf 导出返回空 `Uint8Array(0)` 而非报错。
- **子路径直调**：`./adapters/generic/ass` 重导出 `AssOptionsSchema` / `AssFontSizeMode` / `encodeAssOptions`，`exportBytes(bundle, config?)` 接受 `Uint8Array` 或 `AssOptionsInit` 对象；其余适配器子路径重导出 `AdapterImportOptionsSchema` / `AdapterExportOptionsSchema` / `ExportEmbedMode` / `encodeImportOptions` / `encodeExportOptions`，`importBytes(input, seed?, config?)` 与 `exportBytes(bundle, config?)` 均接受 `Uint8Array` 或选项对象。
- `./adapters/catalog` 导出 `adapterCatalog`（`adapterId` / `npmPath` / `shortFormat` / `payloadKind` / `primaryExtension` / `primaryMime` / 中文名 / 扩展名 / MIME / `canExport` / `importOptions` / `exportOptions`，字段名统一 `snake_case` 并附带平台别名）、`pluginCatalog`（内置插件 ID / 子路径 / slug）、`FORMAT_ALIASES` 与 `resolveAdapterEntry`，由 `scripts/packages-manifest.json` 生成。
- `./lazy` 导出 `loadAdapter` / `loadPlugin` / `selectAdapterIdsForFilename` 与 `ADAPTER_LOADERS` / `PLUGIN_LOADERS`，按 ID / slug / `shortFormat` 动态加载适配器或插件子路径。
- `./runtime`（零 Full/Protobuf/WASM 依赖，亦重导出于 `./lite` 与根入口）导出运行时探测工具：`detectRuntimeProfile`（独立报告 OS/cgroup `memoryLimitMB` 与 V8 `heapLimitMB`，支持 `heapLimitMB` 覆盖）、`selectRecommendedBackend`、`detectWasmCapability`、`supportsWasmGc`、`isMemoryUnderPressure`（分别比对 `rss` 与 `memoryLimitMB`、`heapUsed` 与 `heapLimitMB`）；根入口与 `./core/digest` 导出 `computeContentDigest` / `fillBundleDigests`，根入口及 `DanAnyClient` 同步提供 `createBundleFromRecords` / `createBundleBytesFromRecords` / `client.importRecords` / `client.importRecordsBytes` 从普通记录直接构建带规范 `OriginMeta` 与 SHA-256 `contentDigest` 的 `DanmakuBundle`。
- `./adapters/all` 仅为发行包包含全量适配器的可用性标记，不导出注册表数组。
- 插件子路径（10 个内置插件）导出 `callPlugin(...)`（返回 `{ bundle?, report? }`，无报告的 method 返回 `report: undefined`）、`PLUGIN_ID`、`PLUGIN_METHODS` 与 `component`。

### 流式会话（FRAMES）

`client.createStream(adapterId, options)` 是独立于整批 `import` 的 FRAMES 路径：`stream.push(chunk)` 逐块喂入，`finish()` 返回记录数，`pull()` 取出 `DanmakuBundle` 字节，`close()` 释放。`onProgress` 每块给出 `readBytes` / `totalBytes` 与阶段快照；支持通过 `byteStore` 注入宿主随机读存储。

## 底层 ABI

`process` 走 ABI v1（`dan_any.abi.v1.Request` / `Response`，见 `proto/dan_any/abi/v1/abi.proto`）：`Request.payload` 与 `Response.payload` 均为 `oneof`；`Response.status` 为非负枚举 `AbiStatus`（`0=OK`、`1=VALIDATION_ISSUES`、`2=IN_PROGRESS`、`3=REQUEST_DECODE_ERROR`、`4=BUNDLE_DECODE_ERROR`、`5=UNSUPPORTED_OP`、`6=INTERNAL_ERROR`、`7=CONVERT_ERROR`）。

## 实时轻量入口（`./lite`）

`@dan-uni/dan-any/lite` 是独立于 Full `DanmakuBundle` 体系的轻量实时通道，**零 `@bufbuild/protobuf` 依赖**、单文件约 `440.9 KiB`（gzip `122.0 KiB`，带 `@__PURE__` 标记支持按需 tree-shaking），内置全 38 个适配器、35 个可导出格式与完整轻量插件能力，适用于 Workers、边缘节点、实时 API 与低性能设备：

```js
import { createLiteClient } from "@dan-uni/dan-any/lite";
import * as tencent from "@dan-uni/dan-any/lite/adapters/tencent/json";
import * as biliXml from "@dan-uni/dan-any/lite/adapters/bili/xml";
import * as scriptConvert from "@dan-uni/dan-any/lite/plugins/script-convert";
import * as detaolu from "@dan-uni/dan-any/lite/plugins/detaolu";

// 与 Full createClient().use(...) 完全对称：按需导入独立子路径并注册；
// 全量场景可直接导入 "@dan-uni/dan-any/lite/all"。
const lite = createLiteClient().use([
  tencent.component,
  biliXml.component,
  scriptConvert.component,
  detaolu.component,
]);
const records = lite.importObject(parsedJson, "tencent-json"); // 跳过 JSON.stringify 往返
const { records: cleaned } = lite.runPipeline(records, [
  { pluginId: "script-convert", method: "apply", config: { direction: "simplified" } },
  { pluginId: "detaolu", method: "apply", config: { blockedWords: "刷屏", dedupe: true } },
]);
const xml = lite.exportText(cleaned, "bili-xml", { biliXmlLegacyP8: true, embedMode: "lossy" });
```

- **与 Full 完全对称的子路径拆分**：`./lite` 为零 MoonBit 轻量核心空容器（~7.5 KiB）；每个适配器位于 `./lite/adapters/<platform>/<format>`（导出 `ADAPTER_ID`、`adapter`、`exporter`、`component` 与直调函数）；每个插件位于 `./lite/plugins/<name>`（导出 `PLUGIN_ID`、`plugin`、`component` 与直调函数，其中 `watermark` 与 `script-convert` 独立编译打包，Node 冷启动无需加载全量 Lite）；聚合入口为 `./lite/adapters/all`、`./lite/plugins/all` 与 `./lite/all`。导出选项支持 `embedMode: "lossy" | "none" | "embed"`（`"embed"` 显式抛错提示改用 Full）。
- **繁简词表口径**：基于 OpenCC 标准 BMP 单字表与正字消歧词表（默认不做地区词汇互译，如 `記憶體→记忆体`、`里→裡`）；需大陆/台湾地区术语互译（如 `内存↔記憶體`、`软件↔軟體`）时传入 `regional: true`（或在 `process` 中传 `scriptConvertRegional: true`）。
- **`DLT2` 与统一模型**：列式协议为 `DLT2`（`LITE_ABI_VERSION = 2`），每行含 `sourceTag` 与 `flags`；`placement` 统一为与 Full 对齐的 `1=SCROLL_RTL / 2=SCROLL_LTR / 3=TOP / 4=BOTTOM`。
- **列式零拷贝视图**：`importLiteColumns` 返回基于 `DLT2` 二进制布局的 `Uint32Array`/`Int32Array` 零拷贝视图，并可直接传回 `exportLite` / `processLite`。
- **数值精度说明**：JS 侧 JSON 通道通过宿主原生 `JSON.parse` 与对象直通提速；未加引号的 JSON 整数受 IEEE-754 安全整数（`≤ 2^53 - 1`）限制，带引号的大整数 ID（如 `id_str`）或 WASM 字节扫描路径保留完整 64 位精度。

## 体积与性能

- Full 根入口体积约 `999.8 KiB`（gzip `196.4 KiB`），按需叠加单个适配器；实时轻量入口 `./lite` 单文件约 `440.9 KiB`（gzip `122.0 KiB`，支持 bundler 按需 tree-shaking）即可覆盖全 38 平台与完整轻量插件能力。
- 完整 Full vs Lite 与 WASM 对比数据见仓库根 [README.md](../../README.md)。
