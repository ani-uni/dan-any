# @ani-uni/dan-any（WASM）

dan-any v3 的 WebAssembly 绑定。用标准 `WebAssembly.instantiate` 初始化，初始化后 API
与 JS 包 `@dan-uni/dan-any` 完全等效。

## 使用

```js
import { initDanAny } from "@ani-uni/dan-any";

const client = await initDanAny(fetch(wasmUrl));
// 也接受 ArrayBuffer / Uint8Array / Promise<BufferSource|Response>；不读文件路径。
```

底层为线性内存 ABI v1（7 个标量导出）：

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

`Request.op`：`OP_ECHO` / `OP_VALIDATE` / `OP_DEDUPE` / `OP_MERGE` / `OP_SIMILAR` /
`OP_DETECT` / `OP_PARSE_IMPORT` / `OP_COMPONENT_CALL` / `OP_CONVERT` / `OP_EXPORT`。

`OP_DETECT` / `OP_PARSE_IMPORT` / `OP_COMPONENT_CALL` / `OP_CONVERT` / `OP_EXPORT`
依赖宿主注入的组件回调。WASM 线性内存后端不提供执行中回调宿主的能力，`initDanAny`
对这些 op 使用同一 `bindings/abi` 分发编译出的 MoonBit 核心（与 WASM 逐字节一致），
其余 op 走已加载的 WASM 模块；所有转换逻辑始终在 MoonBit 内，不在 TS 中编排。

`OP_CONVERT` / `OP_EXPORT` 的 `Request.adapter_registrations` 由宿主**显式注入**，
每项含 `id` / `component_id`（导入）/ `detect_component_id` / `export_component_id`，
能力位与结构化 AdapterInfo。transformer id 由 `dan_any.adapter.<slug>` 推导为
`dan_any.transformer.<slug>`；`OP_EXPORT` 接受 `output_adapter_id: "auto"`。

## 子路径

`./core/*`、`./adapters/<platform>/<format>`、`./plugins/<name>`、`./adapters/all`、
`./gen/*`。

## 环境注入

JS 与 WASM 客户端在构造时自动采集宿主时区并注入 MoonBit：`TZ`（`Intl`）与
`TZ_OFFSET_SECONDS`（`Date` 当前偏移）。WASM 客户端同时注入线性内存实例与 JS 核心，
因为组件类 op 由 JS 核心执行。可用 `createClient(options)` / `initDanAny(source, options)`
的 `env` 补充或覆盖（如 `TZIF_ID`/`TZIF_BYTES`），`autoEnv: false` 关闭自动采集，
或构造后调用 `client.setEnv(entries)`。实例池用 `envRequest: encodeEnvRequest(entries)`
为每个新实例注入同一份快照。裸 WASM 调用方可直接发送 `OP_ENV_SET` Request。

固定偏移不反映历史夏令时；需要精确的本地日历日请提供 TZif 字节。

## 非 JS 宿主

裸 WASM 模块只导出上面的 7 个标量 ABI，**没有组件注册函数**。Rust/Go 等宿主直接加载
`.wasm` 时可以发送 `OP_COMPONENT_CALL`，但无法在执行中注册 adapter/插件组件，会返回
`STATUS_UNSUPPORTED_OP`。这类宿主有两种可行路径：

1. 使用函数式子路径：导入 `@ani-uni/dan-any/plugins/<name>` 的
   `runPlugin(PluginRequest bytes) -> PluginResponse bytes`（由 MoonBit JS 产物提供），
   在自己的 JS/Node 侧完成组件调用；
2. 自行实现 `bindings/abi` 分发（Request/Response proto 在 `proto/dan_any/abi/v1/abi.proto`），
   并把 `core`/`plugins/*` 编译为目标语言，或在宿主进程中提供等价的组件注册与调用。

WASM 组件回调需要宿主函数指针 import，当前 MoonBit WASM 后端未提供稳定导出，不在 ABI v1 范围内。
