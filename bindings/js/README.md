# @ani-uni/dan-any（JS）

dan-any 的 ESM 构建产物，输入/输出为 protobuf 二进制
（`dan_any.abi.v1.Request` / `Response`，见 `proto/dan_any/abi/v1/abi.proto`）。

## 使用

```js
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { RequestSchema, ResponseSchema, Op } from "./gen/dan_any/abi/v1/abi_pb.js";
import { dan_any_js_process } from "@ani-uni/dan-any";

const request = toBinary(RequestSchema, create(RequestSchema, {
  op: Op.ECHO,
  batch: batchBytes, // dan_any.v3.ImportBatch 编码
}));
const response = fromBinary(ResponseSchema, dan_any_js_process(request));
if (response.status !== 0) throw new Error(`status=${response.status}`);
```

adapter 以组件形式加载：`dan_any_register_component(id, handler)` 注册后调用
`dan_any_import(input, id, codecHint)`。`Bytes` 映射为 `Uint8Array`，无运行时依赖；
浏览器可直接使用（纯 ESM）。

支持的操作：`OP_ECHO` / `OP_VALIDATE` / `OP_DEDUPE` / `OP_MERGE` / `OP_SIMILAR` /
`OP_DETECT` / `OP_PARSE_IMPORT` / `OP_COMPONENT_CALL`。状态码与语义见
`bindings/wasm/README.md`。
