# dan-any

跨语言弹幕数据与转换框架。以 Protobuf 为规范数据契约，MoonBit 为参考实现，
提供 CLI、JavaScript 与 WebAssembly 绑定。

## 能力

- **Adapter**：将各平台弹幕文件解析为标准 `ImportBatch`（保留原始字节与保真信息）。
- **Transformer**：将标准记录导出为目标格式。
- **统一解析器**：自动解压（gzip/zlib/deflate/brotli）与格式识别；adapter 只处理已解压字节。
- **ASS 转换**：ASS ↔ ImportBatch，含碰撞布局、可见行解析。
- **处理**：校验、过滤、权重信号（`core/dan-any-core/processing`）。批内去重/合并/相似度由 detaolu 插件提供。
- **跨批合并**：多个 `ImportBatch` 在 core 直接合并（保留全部记录与来源，可选去重；同 `record.id` 不同 digest 报错）。CLI `merge` 与 client `merge()` 走同一实现。
- **导入期无重复约束**：parser 导入后按 `(adapter_id, platform_id)` 与 `(adapter_id, content_digest)` 自动去重（namespace = adapter_id，跨接口/跨格式互不合并，不记 loss）。
- **直接转换**：输入文件 → 自动/指定 adapter → ImportBatch → 指定输出 adapter。
- **插件统一 API**：所有插件共用 `PluginRequest/PluginResponse` envelope；函数式（子路径直接调用 `pluginCall`）与 client 式（`registerPluginModule` 后 `client.plugin`）双通道。`plugins/all` 一次汇总全部内置插件组件。
- **Curation 插件**：跨来源 ID 匹配与时间轴对齐建议（`plugins/curation`）；不做合并/过滤/去重。
- **Analytics 插件**：时间轴热力图、每日弹幕热力与弹幕内容统计（`plugins/analytics`）。
- **Ad-offset 插件**：renren 等源的前置广告时长补偿（负时间丢弃并出报告，`plugins/ad-offset`）。
- **Detaolu 插件**：过滤、去重、合并、相似度（`run`/`strict_deduplicate`/`dedupe`/`merge`/`similar` method）。
- **Federation-dedupe 插件**：danuni 联邦实例间按摘要避免重复缓存外部来源弹幕（`plugins/federation-dedupe`）。
- **权重公式插件**：从信号扩展按配置计算 0..1 权重（`plugins/weight-formula`）。
- **交换格式**：`dan_any.v3.DanmakuBundle` / `ImportBatch`（`proto/dan_any/v3/`）。

支持的平台与格式见 `adapters/`（每个 `adapters/<platform>/<carrier>` 为独立子包）；
CLI 静态链接 `adapters/all` 中的全体内置 adapter。第三方 adapter 参考 `templates/adapter-package/`。

## CLI

```sh
moon run cli/src/main -- detect <file>
moon run cli/src/main -- import <file> -o batch.binpb
moon run cli/src/main -- export batch.binpb -o out.xml
moon run cli/src/main -- export batch.binpb --adapter dan_any.adapter.bili-xml -o out.xml
moon run cli/src/main -- convert in.xml --from auto --to dan_any.adapter.danuni-v2-json -o out.json
moon run cli/src/main -- merge batch1.binpb batch2.binpb -o merged.binpb
moon run cli/src/main -- merge batch1.binpb batch2.binpb --dedupe -o merged.binpb
```

也可直接通过 moonx 运行：

```sh
moonx ani-uni/dan-any/cli/src/main@<version> detect <file>
```

`detect` 按文件识别格式；`import` 支持 `--platform`/`--adapter`/`--codec` 指定，输出完整 ImportBatch。进度随解析逐条递增，跑满即解析完成；
`export` 未指定 `--adapter`（或指定 `auto`）时按 ImportBatch 来源自动选择输出 adapter；
也可显式指定 adapter。`-o` 缺省时输出到 stdout。

`convert` 直接把输入文件转成目标格式；`--to` 指定输出 adapter（也接受 transformer id / 裸 slug）。
`--from` 选择输入 adapter：`auto`（全量检测）、`platform:<平台>`（平台内检测）、
`group:id1,id2`（给定组内检测，按顺序优先）或直接写 adapter id；缺省按 `auto`
（提供 `--platform` 时按 `platform:<平台>`）。

`merge` 接收两个或更多 ImportBatch 文件，默认保留全部记录与来源；同 `record.id` 但 digest 不同则报错。
`--dedupe` 在合并后再执行一次去重。`import`/`convert` 接受 `--seed <u64>` 指定 record ID 生成种子，
缺省由输入字节派生（不同文件不会撞 ID）；`created_at_ms` 是真实时间，不受种子影响。

## JavaScript（`@dan-uni/dan-any`）

```sh
./scripts/build-npm.sh            # 自动生成代码 + 两个 npm 包（或分步：build-js/build-wasm/...）
```

```sh
./scripts/build-js.sh             # MoonBit JS 产物 → bindings/js/moonbit-dist
./scripts/build-exports.sh        # core/adapters/plugins 子路径的 MoonBit JS 产物
(cd bindings/js && vp install && vp pack)  # npm 包 → bindings/js/dist
```

自动生成的代码不入库，构建脚本会先运行 `./scripts/generate-code.sh`。

友好 API 使用 TS 原生类型（`string` / JSON / `File` / `ArrayBuffer` / `Buffer` / `Uint8Array`）。
`File` 的文件名参与格式识别收窄。主入口不内置任何 adapter，组件由宿主显式注册：

```js
import { createClient } from "@dan-uni/dan-any";
import * as bili from "@dan-uni/dan-any/adapters/bili/xml";

const client = createClient();
// registerComponentModule 返回可直接用的注册元数据（detect/import/export 各自独立 handler）；
// systemHint 由 File.name 自动进入，无需手工传 filename。
const biliReg = client.registerComponentModule("dan_any.adapter.bili-xml", bili.component);
const batchA = await client.import(file, "dan_any.adapter.bili-xml", {
  adapters: [biliReg], // 提供 registrations 后走统一解析器，contentType/codecHint 才会生效
});
// 第二批可来自另一个文件；这里复用同一输入以保证片段可复制运行。
const batchB = await client.import(file, "dan_any.adapter.bili-xml", {
  adapters: [biliReg],
});

const merged = client.merge([batchA, batchB]); // 同步；保留全部记录
const deduped = client.merge([batchA, batchB], { dedupe: true });

// 只要字节：不把大批记录解码成 JS 对象。
const batchBytes = await client.importBytes(file, "dan_any.adapter.bili-xml", {
  adapters: [biliReg],
});
// 字节级摘要/投影：不 Decode，适合 worker 里做大文件统计。
const summary = client.batchSummary(batchBytes); // 只做顶层计数，默认不扫 position
const ranged = client.batchSummary(batchBytes, { include: ["position"] }); // 才计算 min/max
const advanced = client.batchSummary(batchBytes, { include: ["advanced", "authors"] });
const recordsOnly = client.projectBatch(batchBytes, { topLevelFields: [1] });
const leanLinks = client.projectBatch(batchBytes, {
  topLevelFields: [1, 2, 3], originFields: [1, 2, 3, 7], linkFields: [1],
});
const chunks = client.splitBatch(batchBytes, { recordsPerChunk: 3000 }); // 默认 recordsOnly
const mergedBytes = client.mergeBytes([batchA, batchB]); // 合并只返回字节

// 合并进度：processed/total 以输入批次为单位；不传 progressStepUnits 时按批次数自动放大。
const mergedWithProgress = client.merge([batchA, batchB], {
  onProgress: (p) => console.log(p.processed, p.total),
});
```

`client.import()` 默认用输入字节 SHA-256 派生 record ID 种子，可用 `{ seed: 123n }` 覆盖；
`createdAtMs` 仍是真实时间，不被种子覆盖。

`importBytes()` 与 `import()` 共用同一导入会话，只跳过最后一步 `ImportBatch` 解码；
`batchSummary()` / `projectBatch()` 在 core 里做 wire 级扫描与字节拷贝，不会在 JS 堆里物化记录。
`projectBatch` 的 mask 为空表示该层全部保留（含未知字段），非空只保留列出的字段号；
`linkFields:[1]` 只保留 `OriginLink.record_id`，丢掉 locator 以缩小统计输入。
`batchSummary(..., { include })` 可选扫描 `position` / `advanced` / `authors`；默认只做顶层计数，
不进入 record 内部，需要 min/max 时显式传 `include:["position"]`。
`splitBatch` 默认 `recordsOnly`（每片只含 records），`mode:"fullMetadata"` 会按 record_id
过滤 links/weights/relations，并只复制被引用到的 origins / attachments（附件没有 raw.sha256
引用时整体保留，避免破坏 locator-only 的附件）。`mergeBytes` 与 `merge` 共用
`onProgress` / `progressStepUnits` / dedupe，只是不解码返回值。

`import` 传 `onProgress` 时 FINISH 会走导入 job 框架，把去重/序列化阶段作为可让出的作业；
**解析本身仍是一次性整批完成**（增量 adapter 解析经基准验证会慢 30–50%，未实现），
所以出现的是 `DEDUPE` / `SERIALIZE` 阶段，不是逐条解析进度。

`merge` 传 `onProgress` 时按输入批次分片让出并给出真实百分比；不传时仍是单次
`OP_MERGE_BATCHES` 调用，没有额外解码/编码或内存开销。三个可分片接口
（`export` / `plugin` / `merge`）的 `progressStepUnits` 缺省为 `"auto"`：大批次自动放大步长，
也可传数字固定每片单位数。

`registerComponentModule` 按 role 分出独立组件 key（import=`id`、detect=`id:detect`、export=transformer id），
返回的 `AdapterRegistrationInit` 含正确 `platform`/`carrier`/能力标志，可直接用于 `convert`/`export`/`import`。
旧版"用同一 handler 处理 import/detect/export"的行为已移除（会把 detect/export 误分发为 import）。

`detect` / `import` / `convert` 均为异步（返回 Promise，因为读 `File`/`Blob` 字节是异步的）；
两个包的调用方式一致。

`convert` 走 core 的统一 `import → export` 编排，adapter 由调用方通过
`options.adapters` 显式注入；`client.detect()` / `client.import()` 传入 `options.adapters`
后也走统一解析器（服从 detectOptions），否则兼容旧的全局组件广播/直调路径。
`./adapters/catalog` 子路径导出 `adapterCatalog`（id / 子路径 / 中文名 / 扩展名 / MIME / canExport），
由 `scripts/adapter-catalog.tsv` 生成，宿主无需维护对照表。
`./adapters/all` 子路径只是"该包在发行版本中包含全体 adapter"的可用性标记，**不导出注册表数组**；
注册表需由宿主按子路径 `registerComponentModule` 后收集返回的元数据自行构建。

### 插件调用

所有插件统一使用 `PluginRequest/PluginResponse`：`config` / `batch` 必须是按插件 proto
用 `toBinary` 编码的 `Uint8Array`，`report` 是响应中的 protobuf 字节。函数式子路径：

```js
import { callPlugin, PLUGIN_ID, PLUGIN_METHODS } from "@dan-uni/dan-any/plugins/federation-dedupe";
import { FederationDedupeConfigSchema, FederationDedupeReportSchema } from "@dan-uni/dan-any/gen/dan_any/v3/federation_dedupe_pb";

const report = callPlugin(
  PLUGIN_ID, "dedupe",
  FederationDedupeConfigSchema, { selfInstanceId: "instance-a" },
  batchBytes,
  FederationDedupeReportSchema,
);
```

`PLUGIN_METHODS` 给出每个 method 的 config/report 消息名；client 式通道用
`client.registerPluginModule(id, component)` 后 `client.plugin(id, method, configBytes, batchBytes)`。
导入期自动去重（namespace = adapter_id）写入 `ImportBatch.dedupe_report`；
跨批次去重由宿主持久化 `./core/processing` 的 `extract_dedupe_keys` / `filter_by_keys` 返回的键。
`createClient()` 同步返回 client；根入口与子路径都导出 `ready`（已完成的 Promise），
`await createClient()`、`await ready` 的写法在两个包里通用。

## WebAssembly（`@ani-uni/dan-any`）

```sh
./scripts/build-npm.sh            # 推荐：自动生成代码 + 两个 npm 包
./scripts/build-wasm.sh           # → bindings/wasm/moonbit-dist/{dan-any.wasm,full/*.wasm}
./scripts/build-exports.sh        # core/adapters/plugins 子路径的 MoonBit JS 产物
(cd bindings/wasm && vp install && vp pack)  # npm 包 → bindings/wasm/dist
```

```js
import { createClient } from "@ani-uni/dan-any";

const client = await createClient(); // 异步：初始化 wasm；Vite 8 零配置，不需要复制 .wasm
```

包内是一个 `full` 组合包（核心 + 全部内置适配器与插件），分 wasm-gc（默认）与线性内存两个文件。
初始化后 client 的接口与 JS 包相同，子路径导出名也一致。与 JS 包的差别：`createClient()` 是异步的，
子路径的同步函数前要先 `await ready`，不支持宿主自定义组件与宿主 `byteStore`。
进度与 JS 包共用一份定义：`client.progress()` / `client.onProgress(cb)` 能读到正在运行的操作、
阶段与计数；可分片导出/合并/插件在传 `onProgress` 时按 `progressStepUnits`（缺省 auto）让出，
单次调用内也有真实百分比。
Vite 6/7 的开发模式需要 `optimizeDeps.exclude: ["@ani-uni/dan-any"]`。
`target`、`ready`、能力边界与底层的 7 个标量 ABI 见 `bindings/wasm/README.md`。

## 贡献

见 `CONTRIBUTOR.md`。

## 许可

`LGPL-3.0-or-later`
