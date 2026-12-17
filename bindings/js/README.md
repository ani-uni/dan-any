# @dan-uni/dan-any（JS）

dan-any v3 的 JS 绑定。TS 友好对象 API，输入输出支持 `string` / `File` / `Blob` /
`ArrayBuffer` / `ArrayBufferView` / `Uint8Array`；`File` 的文件名参与格式识别收窄。
`BinaryInput` 只接受这些原生二进制来源，不接受普通对象（避免静默 `JSON.stringify`）。
交换类型是 `dan_any.v3.DanmakuBundle`（字节或对象）。失败时抛 `DanAnyError`，
其 `code` 为 ABI 状态码、插件状态码或 `"INVALID_INPUT"` / `"UNSUPPORTED"` /
`"NOT_REGISTERED"`，并带 `phase` 与 `details` 上下文。

## 使用

```js
import { createClient } from "@dan-uni/dan-any";
import * as bili from "@dan-uni/dan-any/adapters/bili/xml";

const client = createClient();
client.use(bili.component); // 有状态注册：detect/import/export 一次就绪

const bundle = await client.import(input, "dan_any.adapter.bili-xml", { codecHint: "none" });
const out = client.export(bundle, "dan_any.adapter.bili-xml"); // 无需再传 registrations
const result = await client.convert(input, { from: "bili-xml", to: "bili-xml" });
```

`client.use()` 从组件的 `component_info()` 自动推导 adapter id 与平台/载体，分别注册
detect/import/export handler；调用 `import`/`convert`/`export` 不必再传 `adapters`，也无需
知道 `dan_any.transformer.*` id。需要显式 id 时用 `{ id, component }` 形式，也可传数组，
返回 client 本身可链式调用。底层仍有 `registerAdapter` / `registerComponentModule` /
`registerPluginModule` / `registerPlugin` / `registerAdapterComponent`。

主入口提供：`abiVersion` / `process`（底层 Request→Response 二进制）、`detect` /
`import` / `importBytes` / `convert`（异步，支持原生 `File`/`Blob`）、`batchSummary` /
`projectBatch` / `splitBatch`（字节级摘要/投影/分片，不 Decode）、`merge` / `mergeBytes` /
`export` / `validate` / `plugin` / `createStream` / `setEnv` / `progress` / `onProgress` /
`use` / 各类注册函数。

`importBytes` 返回 DanmakuBundle 字节，不在客户端解码；`batchSummary` / `projectBatch`
在 core 里做 wire 级扫描与字节拷贝。`merge` 传 `onProgress` 时按输入批次分片，
不传时仍是单次调用。

底层仍是 ABI v1（`dan_any.abi.v1.Request` / `Response`，见 `proto/dan_any/abi/v1/abi.proto`）：
`Request.payload` 与 `Response.payload` 均为 `oneof`；`Response.status` 用非负枚举
`AbiStatus`（0=OK、1=VALIDATION_ISSUES、2=IN_PROGRESS、3=REQUEST_DECODE_ERROR、
4=BUNDLE_DECODE_ERROR、5=UNSUPPORTED_OP、6=INTERNAL_ERROR、7=CONVERT_ERROR），
没有负值状态码。`process` 与所有 schema 均从主入口导出，供高级用法直接构造二进制请求。

进度与 WASM 包共用同一份定义（`dan_any.v3.ProgressState`，见
`proto/dan_any/v3/progress.proto`）：`client.progress()` 读最近快照，
`client.onProgress(cb)` 监听；`export` / `plugin` / `detect` / `convert` 的 `onProgress`
事件里带 `state`（操作、阶段、处理流程与计数）。`detect` 的 `processed/total` 是
「已测试/待尝试」适配器数，`state.componentId` 是当前适配器；命中用适配器的
`<id>:detect`（与 core `detect_all` 同口径），命中后 `import` 只解析一次；
detect 组件缺失时由调用方回退到试导入。可分片导出、合并与可分片插件（analytics /
detaolu 的主要方法）传 `onProgress` 时按 `progressStepUnits` 让出，单次调用内也能拿到
真实百分比；缺省 `"auto"`（大批次自动放大步长），不传 `onProgress` 时一次调用完成。

### 子路径与清单

`./core/*`、`./adapters/<platform>/<format>`、`./plugins/<name>`、`./plugins/all`、
`./adapters/all`、`./adapters/catalog`、`./gen/*`。`./adapters/catalog` 导出
`adapterCatalog`（id / 子路径 / 中文名 / 扩展名 / MIME / canExport，由
`scripts/packages-manifest.json` 生成）；`./adapters/all` 子路径只是可用性标记，
不导出注册表数组。子路径的插件导出 `callPlugin(...)` 返回 `{ bundle?, report? }`
（无报告的 method 为 `report: undefined`，不抛错），并导出 `PLUGIN_ID` /
`PLUGIN_METHODS`；其 `component` 对象可传给 `client.use()`。

### 流式会话

`client.createStream(adapterId, options)` 是独立于整批 `import` 的 FRAMES 路径：
`stream.push(chunk)` 逐块喂入，`finish()` 得到记录数，`pull()` 取出 DanmakuBundle 字节，
`close()` 释放；`onProgress` 每块给出 `readBytes`/`totalBytes` 与阶段快照，`byteStore`
可注入宿主随机读存储。

根入口与每个子路径都导出 `ready`：JS 包没有异步初始化，它是已完成的 Promise，
只为与 WASM 包 `@ani-uni/dan-any` 的写法一致（`await ready` 在两边都能跑）。
