# @dan-uni/dan-any（JS）

dan-any v3 的 JS 绑定。TS 友好对象 API，输入输出支持 `string` / JSON / `File` /
`ArrayBuffer` / `Buffer` / `Uint8Array`；`File` 的文件名参与格式识别收窄。

## 使用

```js
import { createClient } from "@dan-uni/dan-any";
import * as bili from "@dan-uni/dan-any/adapters/bili/xml";

const client = createClient();
client.registerComponentModule("dan_any.adapter.bili-xml", bili.component);
const batch = await client.importBatch(input, "dan_any.adapter.bili-xml"); // 异步；File.name 自动进入 sourceHint
const out = client.exportBatch(batch, "dan_any.transformer.bili-xml", [
  {
    id: "dan_any.adapter.bili-xml",
    platform: "bili",
    carrier: "xml",
    canExport: true,
    exportComponentId: "dan_any.transformer.bili-xml",
  },
]);
```

主入口提供：`abiVersion` / `process`（底层 Request→Response 二进制）、`detect` /
`importBatch` / `convert`（三者异步，支持原生 `File`/`Blob`）、`exportBatch` / `validate` /
`registerAdapterComponent` / `registerComponentModule`。

`convert` 发送 `OP_CONVERT`，转换逻辑在 MoonBit core 里完成；adapter 由调用方通过
`options.adapters` 显式注入（主入口不内置任何 adapter）。`./adapters/all` 子路径提供
全体内置 adapter 的显式注册表。

底层仍是 ABI v1（`dan_any.abi.v1.Request` / `Response`，见 `proto/dan_any/abi/v1/abi.proto`）；
`process` 与所有 schema 均从主入口导出，供高级用法直接构造二进制请求。

子路径：`./core/*`、`./adapters/<platform>/<format>`、`./plugins/<name>`、
`./gen/*`。状态与 op 语义见 WASM 包 README。
