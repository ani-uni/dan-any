# dan-any WASM ABI v1

> 协议定义见 `proto/dan_any/abi/v1/abi.proto`。加载器：`bindings/wasm/loader.mjs`。

## 1. 约束

- 仅标量导出（Int32/Unit），不暴露内部内存布局。
- 输入/输出为 protobuf 二进制：`dan_any.abi.v1.Request` / `Response`。
- 错误以状态码返回，不跨 ABI 抛异常。
- 不提供指针导出；宿主通过 `input_write_byte` / `result_read_byte` 逐字节读写缓冲。

## 2. 导出函数

| 函数 | 签名 | 说明 |
|---|---|---|
| `dan_any_abi_version` | `() -> Int32` | ABI 版本（当前 1） |
| `dan_any_alloc` | `(len: Int32) -> Int32` | 分配输入缓冲，返回容量；`len < 0` 返回 0 |
| `dan_any_input_write_byte` | `(offset: Int32, byte: Int32) -> Unit` | 写输入缓冲；越界忽略 |
| `dan_any_process` | `(input_len: Int32) -> Int32` | 处理 Request，Response 写入输出缓冲；0 = 传输成功，-1 = 传输失败 |
| `dan_any_result_len` | `() -> Int32` | 输出结果长度 |
| `dan_any_result_read_byte` | `(offset: Int32) -> Int32` | 读输出结果（0-255）；越界返回 -1 |
| `dan_any_release` | `() -> Unit` | 释放输入/输出缓冲 |

## 3. 生命周期

```text
dan_any_alloc(n)
  → dan_any_input_write_byte(0..n-1)
  → dan_any_process(n)
  → dan_any_result_len() / dan_any_result_read_byte(0..len-1)
  → dan_any_release()
```

- 每次 `process` 前建议先 `release`（loader 已这样做），避免残留旧缓冲。
- `release` 后宿主不得再读取结果（`result_len` 返回 0，`result_read_byte` 返回 -1）。
- 可以复用模块实例：`release` → `alloc` → 写入 → `process`。

## 4. 协议与状态码

`Request.op`：`OP_ECHO` / `OP_VALIDATE` / `OP_DEDUPE` / `OP_MERGE` / `OP_SIMILAR` / `OP_DETECT` / `OP_PARSE_IMPORT` / `OP_COMPONENT_CALL`。

`Response.status`：

| 值 | 含义 |
|---|---|
| `0` | OK |
| `1` | VALIDATION_ISSUES（`OP_VALIDATE` 发现问题，明细在 `errors`） |
| `-1` | REQUEST_DECODE_ERROR |
| `-2` | BATCH_DECODE_ERROR（`Request.batch` 不是合法 ImportBatch） |
| `-3` | UNSUPPORTED_OP |
| `-4` | INTERNAL_ERROR |

传输层（`dan_any_process` 返回值）：`0` = 成功产生 Response（空字节是合法的全默认 Response）；`-1` = 模块内部异常或参数越界。

## 5. 操作语义

- `OP_ECHO`：解码 `ImportBatch` 后原样重编码（验证编解码一致性）。
- `OP_VALIDATE`：逐条 `validate_record`；问题格式 `"record_id: CODE@path: message"`。
- `OP_DEDUPE`：Origin 同 id 合并视图（`origins` 替换为去重结果）+ 语义重复关系追加到 `relations`；记录不删除。
- `OP_MERGE`：`lifetime_ms` 时间窗内合并；返回合并视图（`records` 为合并后集合），`merge_groups` 与 `RELATION_DERIVED` 关系追加；**原始成员记录仍在调用方输入中**，未删除。
  - 合并产物 id 由确定性 Provider 生成：`created_at_ms` 作为 UUIDv7 时间种子。宿主应保证不同批次传入不同 `created_at_ms`（或自行持久化后重映射）。
- `OP_SIMILAR`：`threshold`（缺省 0.75）以上产出 `RELATION_SIMILAR`，追加到 `relations`。

## 6. 宿主示例

Node（loader）：

```js
import { loadDanAnyFromFile } from "./loader.mjs";
const abi = await loadDanAnyFromFile("./dist/dan-any.wasm");
const response = abi.process(requestBytes); // Uint8Array（Response 编码）
```

Wasmtime（CLI）：

```sh
wasmtime run --invoke dan_any_abi_version dist/dan-any.wasm   # 输出 1
```

浏览器：

```js
import { loadDanAny } from "./loader.mjs";
const abi = await loadDanAny(await fetch("./dan-any.wasm"));
```

## 7. 解析器与组件调用

`Request` 字段：`input_bytes / detect_options / adapter_id / component_id / component_payload`；
`Response` 字段：`detect / component_result`。

- `OP_DETECT`：统一解析器（`core/dan-any-core/src/parser`），结果写入 `Response.detect`（`DetectResult` 编码）。
- `OP_PARSE_IMPORT`：主包不内置 adapter；`adapter_id` 同时用作组件 id，组件调用器由宿主注入（见 `CONTRIBUTOR.md`）；结果写入 `Response.batch`。
- `OP_COMPONENT_CALL`：通用组件调用，`component_id` + `component_payload` → `Response.component_result`。

JS/WASM 两个绑定共用同一 `bindings/abi` 分发，逐字节一致；WASM 的 7 个标量 ABI 函数不变。
