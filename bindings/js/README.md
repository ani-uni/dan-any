# @dan-uni/dan-any（JS）

dan-any v3 的 JS 绑定。TS 友好对象 API，输入输出支持 `string` / JSON / `File` /
`ArrayBuffer` / `Buffer` / `Uint8Array`；`File` 的文件名参与格式识别收窄。

## 使用

```js
import { createClient } from "@dan-uni/dan-any";
import * as bili from "@dan-uni/dan-any/adapters/bili/xml";

const client = createClient();
// registerComponentModule 按 role 注册独立 handler，返回可直接用的注册元数据。
const reg = client.registerComponentModule("dan_any.adapter.bili-xml", bili.component);
const batch = await client.importBatch(input, "dan_any.adapter.bili-xml", {
  adapters: [reg], // File.name 自动进入 sourceHint；传 adapters 后 contentType/codecHint 生效
});
const out = client.exportBatch(batch, "dan_any.transformer.bili-xml", [reg]);
```

`registerComponentModule` 返回 `AdapterRegistrationInit`（含 `platform`/`carrier` 与各能力标志），
detect/import/export 分别注册在 `id:detect` / `id` / transformer id 三个独立 key，
不再出现"import 抢先接管 detect/export"的误分发。

主入口提供：`abiVersion` / `process`（底层 Request→Response 二进制）、`detect` /
`importBatch` / `convert`（三者异步，支持原生 `File`/`Blob`）、`exportBatch` / `validate` /
`registerAdapterComponent` / `registerComponentModule`。

`convert` 发送 `OP_CONVERT`，转换逻辑在 MoonBit core 里完成；adapter 由调用方通过
`options.adapters` 显式注入（主入口不内置任何 adapter）。`client.detect()` /
`client.importBatch()` 传 `options.adapters` 后也走同一统一解析器，否则兼容旧的全局组件路径。
`./adapters/all` 子路径只是可用性标记，**不导出注册表数组**；注册表由宿主收集
`registerComponentModule` 的返回值自行构建。

底层仍是 ABI v1（`dan_any.abi.v1.Request` / `Response`，见 `proto/dan_any/abi/v1/abi.proto`）；
`process` 与所有 schema 均从主入口导出，供高级用法直接构造二进制请求。

子路径：`./core/*`、`./adapters/<platform>/<format>`、`./plugins/<name>`、
`./gen/*`。状态与 op 语义见 WASM 包 README。
