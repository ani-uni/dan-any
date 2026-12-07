# @ani-uni/dan-any（WASM）

dan-any v3 的 WebAssembly 绑定。包内是一个 `full` 组合包：核心 + 全部内置适配器与插件。
初始化是异步的；之后 client 的使用方式与 JS 包 `@dan-uni/dan-any` 相同。

## 使用

```js
import { createClient, ready } from "@ani-uni/dan-any";

const client = await createClient(); // 异步：需要初始化 wasm
await ready; // 或者只等初始化完成
```

- **Vite 8 零配置**：`createClient()` 不传参数即可。`.wasm` 是依赖自带的资源，构建时输出为带
  hash 的文件，不需要复制到 `public/`。
- **Node**（≥ 20.16 / 22.3）同样不传参数即可，模块直接从包目录读取。
- `createClient({ wasm })` 使用自定义的模块来源（`ArrayBuffer` / `Uint8Array` / `Response` 或它们的
  Promise），此时不使用包内的 `full`。不读文件路径。

### `target`

`createClient({ target })`：`"auto"`（默认）、`"wasm-gc"`、`"wasm"`。

| 目标    | 文件                                     | 说明                                                         |
| ------- | ---------------------------------------- | ------------------------------------------------------------ |
| wasm-gc | `moonbit-dist/full/dan-any-full.gc.wasm` | 需要 Chrome 119 / Firefox 120 / Safari 18.4 / Node 22 或更新 |
| wasm    | `moonbit-dist/full/dan-any-full.wasm`    | 线性内存，兼容更早的引擎                                     |

`"auto"` 按宿主能力选择，不支持 wasm-gc 时回退到 `wasm`；显式指定时不回退。
两个文件各自是按需加载的资源，只会取选中的那个。

### `ready`

`Promise<void>`，根入口与每个子路径都导出。惰性：第一次被 `await`（或 `.then` / `Promise.all`）
时才开始加载，之后总是返回同一个结果；只导入模块不会产生网络请求。

子路径里的同步函数（`info` / `exportBytes` / `runPlugin` / `pluginCall` / `callPlugin` /
`extractDedupeKeys` / `filterByKeys`）须先 `await ready`，未就绪时抛错。`detect` / `import`
本来就是异步的，内部自动等待。

### Vite 6 / 7 的开发模式

Vite 6 / 7 的构建可以直接用。开发模式下依赖预打包会改写模块里的 `.wasm` URL，dev server
对它返回 `index.html`；在 `vite.config` 里加入：

```js
optimizeDeps: { exclude: ["@ani-uni/dan-any"] },
```

加载到的内容不是 WebAssembly 时，报错信息里有同样的提示。

## 能力边界

WASM 在执行中不能回调宿主，与 JS 包相比：

- 全部内置适配器与插件已在 `full` 里，`client.registerComponentModule` / `registerPluginModule`
  是空操作。**不支持宿主自定义组件**：调用未内置的组件会报错并提示改用 JS 包。
- **进度**：执行中不能回调宿主，但每次 ABI 响应都带回一份统一进度快照（正在运行什么、处在哪个
  阶段、已处理/总数）。用 `client.progress()` 读取，`client.onProgress(cb)` 按响应/分片触发；
  `createStream({ onProgress })` 在每块 PUSH 后同时给字节与阶段。
- **detect 进度**：`client.detect(input, { onProgress })` 的事件里 `processed/total` 是「已测试/待尝试」
  的适配器数，`state.componentId` 是当前正在测试的适配器 id；命中即停，`processed` 可能小于 `total`。
  命中判定用适配器自己的 `<id>:detect`（与 CLI/core 的 `detect_all` 同一口径），命中后交给调用方
  `import` 解析一次。只有 detect 组件缺失时才由上层调用方回退到试导入；适配器自身不做试导入式 detect。
- **协同让出**：全部适配器导出（含反向转换器）在传 `onProgress` 时按 `progressStepUnits`
  （缺省 `"auto"`：大批次自动放大步长）分片执行，单次调用内能拿到真实百分比；`client.merge`
  传 `onProgress` 时按输入批次分片；插件 `analytics` 的 heatmap / find_peak / content_stats /
  field_stats / daily_heatmap 与 `detaolu` 的 run / similar 同样可分片。不传 `onProgress`
  仍是一次调用，零额外开销；产物不受分片影响（逐字节一致）。其余插件方法为边界快照。
- `createStream({ byteStore })`（宿主提供随机读存储）需要核心回调宿主，创建流时就报错；
  请改用 `stream.push` 逐块推送，或使用 JS 包。
- Deno 没有全局 `process` 且 `fetch` 不支持 `file://`，需要 `createClient({ wasm: bytes })`。
  把 `node_modules` 整体打进产物的 SSR 部署同样需要显式传 `wasm`。

## 环境注入

默认实例加载时自动采集宿主时区并注入 wasm：`TZ`（`Intl`）与 `TZ_OFFSET_SECONDS`（`Date`
当前偏移），子路径的插件调用与 `client.plugin` 因此都能读到本地时区。`createClient(options)`
的 `env` 可补充或覆盖（如 `TZIF_ID` / `TZIF_BYTES`），`autoEnv: false` 只关闭该 client 自己的
自动注入（实例里已有的不受影响），构造后可用 `client.setEnv(entries)`。实例池用
`envRequest: encodeEnvRequest(entries)` 为每个新实例注入同一份快照。裸 WASM 调用方可直接发送
`OP_ENV_SET` Request。

固定偏移不反映历史夏令时；需要精确的本地日历日请提供 TZif 字节。

## 子路径

`./core/*`、`./adapters/<platform>/<format>`、`./adapters/catalog`、`./plugins/<name>`、`./plugins/all`、
`./adapters/all`、`./gen/*`，导出名与 JS 包的同名子路径一致，全部经 `full` 的
`OP_COMPONENT_CALL` 实现。`./core/*`（`core/processing` 除外）与 `./adapters/all` 只有
`available()` 与 `ready`。

子路径导出的 `component` 对象也可以注册到 JS 包的 client 上：JS 核心编排，wasm 执行组件计算。

## 非 JS 宿主

`moonbit-dist/full/*.wasm` 导出与纯核心相同的 7 个标量函数，并内置全部适配器、插件与
`core/processing` 工具。Rust / Go 等宿主直接加载 `.wasm`，用 Request / Response 二进制驱动全部
op；`OP_COMPONENT_CALL` 的 `component_id` 用内置组件的 id。

| 函数                       | 签名                            | 说明                                                     |
| -------------------------- | ------------------------------- | -------------------------------------------------------- |
| `dan_any_abi_version`      | `() -> Int32`                   | ABI 版本（当前 1）                                       |
| `dan_any_alloc`            | `(len: Int32) -> Int32`         | 分配输入缓冲，返回容量；`len < 0` 返回 0                 |
| `dan_any_input_write_byte` | `(offset, byte: Int32) -> Unit` | 写输入缓冲；越界忽略                                     |
| `dan_any_process`          | `(input_len: Int32) -> Int32`   | 处理 Request，Response 写入输出缓冲；0=传输成功，-1=失败 |
| `dan_any_result_len`       | `() -> Int32`                   | 输出结果长度                                             |
| `dan_any_result_read_byte` | `(offset: Int32) -> Int32`      | 读输出结果（0-255）；越界返回 -1                         |
| `dan_any_release`          | `() -> Unit`                    | 释放输入/输出缓冲                                        |

生命周期：`dan_any_release` → `dan_any_alloc(n)` → `input_write_byte(0..n-1)` →
`dan_any_process(n)` → `result_len`/`result_read_byte` → `release`。空 Response 是合法
的全默认 protobuf 编码，不能当作传输失败。

## 状态码

`Response.status`：0=OK；1=VALIDATION_ISSUES；-1=REQUEST_DECODE；-2=BATCH_DECODE；
-3=UNSUPPORTED_OP；-4=INTERNAL；-5=CONVERT_ERROR。

## 操作

`Request.op`：`OP_ECHO` / `OP_VALIDATE` / `OP_COMPONENT_CALL` / `OP_IMPORT_OPEN` / `OP_IMPORT_PUSH` /
`OP_IMPORT_STEP` / `OP_IMPORT_FINISH` / `OP_IMPORT_PULL` / `OP_IMPORT_CLOSE` / `OP_IMPORT_SET_STORE` /
`OP_MERGE_BATCHES` / `OP_BATCH_SUMMARY` / `OP_BATCH_PROJECT` / `OP_JOB_STEP` / `OP_JOB_ABORT` /
`OP_PROGRESS_QUERY` / `OP_PROGRESS_REGISTER` / `OP_ENV_SET`。全部 op 都在同一个 wasm 里执行。
detect / import / convert / export 由导入会话 op 与 `OP_COMPONENT_CALL` 组合完成，
所有转换逻辑始终在 MoonBit 内，不在 TS 中编排。

`OP_IMPORT_SET_STORE`（宿主随机读存储）需要回调宿主，在 `full` 里不可用；`OP_PROGRESS_REGISTER`
依赖宿主注册的回调组件。`OP_JOB_STEP` / `OP_JOB_ABORT` / `OP_PROGRESS_QUERY` 与
`Request.want_progress` / `job_budget_units`、`Response.progress_state` 承载统一进度与分片让出，
状态定义见 `proto/dan_any/abi/v1/progress.proto`。`OP_BATCH_SUMMARY` / `OP_BATCH_PROJECT`
只做 wire 级扫描与字节拷贝，不 Decode `ImportBatch`。

WASM 组件回调需要宿主函数指针 import，当前 MoonBit WASM 后端未提供稳定导出，不在 ABI v1 范围内。
