# @dan-uni/dan-any（JS 绑定，ABI v1）

dan-any v3 核心的 ESM 构建产物。输入/输出为 protobuf 二进制
（`dan_any.abi.v1.Request` / `Response`，定义见 `proto/dan_any/abi/v1/abi.proto`）。

## 构建

```sh
./scripts/build-js.sh
# → bindings/js/dist/{api.js, api.d.ts, moonbit.d.ts}
```

## 使用（Node / Bun）

```js
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { RequestSchema, ResponseSchema, Op } from "./gen/dan_any/abi/v1/abi_pb.js";
import { dan_any_js_process, dan_any_js_abi_version } from "@dan-uni/dan-any";

const request = toBinary(RequestSchema, create(RequestSchema, {
  op: Op.ECHO,
  batch: batchBytes, // dan_any.v3.ImportBatch 编码
}));
const response = fromBinary(ResponseSchema, dan_any_js_process(request));
if (response.status !== 0) throw new Error(`status=${response.status}`);
```

浏览器同样可用（纯 ESM，无 Node 依赖）。

## 支持的 op

`OP_ECHO` / `OP_VALIDATE` / `OP_DEDUPE` / `OP_MERGE` / `OP_SIMILAR`。
状态码与语义见 `bindings/wasm/ABI.md` §4-§5（JS 与 WASM 共享同一分发层）。

## 类型声明

`dist/api.d.ts` 由 MoonBit JS 后端生成；`Bytes` 映射为 `Uint8Array`，
`String` 映射为 `string`。无运行时依赖。
