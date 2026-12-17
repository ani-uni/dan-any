# dan-any

跨语言弹幕数据与转换框架。以 Protobuf 为规范数据契约，MoonBit 为参考实现，
提供 CLI、JavaScript 与 WebAssembly 绑定。

## 能力

- **Adapter**：将各平台弹幕文件解析为标准 `DanmakuBundle`（保留原始字节与保真信息）。
- **Transformer**：将标准记录导出为目标格式。
- **统一解析器**：自动解压（gzip/zlib/deflate/brotli）与格式识别；adapter 只处理已解压字节。
- **ASS 转换**：ASS ↔ DanmakuBundle，含碰撞布局、可见行解析。
- **处理**：校验、过滤、权重信号（`core/dan-any-core/processing`）。批内去重/合并/相似度由 detaolu 插件提供。
- **跨批合并**：多个 `DanmakuBundle` 在 core 直接合并（保留全部记录与来源，可选去重；同 `record.id` 不同 digest 报错）。CLI `merge` 与 client `merge()` 走同一实现。
- **导入期无重复约束**：parser 导入后按 `(adapter_id, platform_id)` 与 `(adapter_id, content_digest)` 自动去重（namespace = adapter_id，跨接口/跨格式互不合并，不记 loss）。
- **直接转换**：输入文件 → 自动/指定 adapter → DanmakuBundle → 指定输出 adapter。
- **插件统一 API**：所有插件共用 `PluginRequest/PluginResponse` envelope；函数式（子路径直接调用 `callPlugin`）与 client 式（`client.use(plugin.component)` 后 `client.plugin`）双通道。`plugins/all` 一次汇总全部内置插件组件。
- **Curation 插件**：跨来源 ID 匹配与时间轴对齐建议（`plugins/curation`）；不做合并/过滤/去重。
- **Analytics 插件**：时间轴热力图、每日弹幕热力与弹幕内容统计（`plugins/analytics`）。
- **Ad-offset 插件**：renren 等源的前置广告时长补偿（负时间丢弃并出报告，`plugins/ad-offset`）。
- **Detaolu 插件**：过滤、去重、合并、相似度（`run`/`strict_deduplicate`/`dedupe`/`merge`/`similar` method）。
- **Federation-dedupe 插件**：danuni 联邦实例间按摘要避免重复缓存外部来源弹幕（`plugins/federation-dedupe`）。
- **权重公式插件**：从信号扩展按配置计算 0..1 权重（`plugins/weight-formula`）。
- **交换格式**：`dan_any.v3.DanmakuBundle`（`proto/dan_any/v3/bundle.proto`）。

支持的平台与格式见 `adapters/`（每个 `adapters/<platform>/<carrier>` 为独立子包）；
CLI 静态链接 `adapters/all` 中的全体内置 adapter。第三方 adapter 参考 `templates/adapter-package/`。

## CLI

```sh
moon run cli/src/main -- detect <file>
moon run cli/src/main -- detect --group dan_any.adapter.bili-xml,dan_any.adapter.bili-pb <file>
moon run cli/src/main -- import <file> -o bundle.binpb
moon run cli/src/main -- import <file> --attachment original -o bundle.binpb
moon run cli/src/main -- export bundle.binpb -o out.xml
moon run cli/src/main -- export bundle.binpb --adapter dan_any.adapter.bili-xml -o out.xml
moon run cli/src/main -- convert in.xml --from auto --to dan_any.adapter.danuni-v2-json -o out.json
moon run cli/src/main -- merge bundle1.binpb bundle2.binpb -o merged.binpb
moon run cli/src/main -- merge bundle1.binpb bundle2.binpb --dedupe -o merged.binpb
moon run cli/src/main -- validate bundle.binpb
moon run cli/src/main -- summary bundle.binpb --include position,advanced,authors
moon run cli/src/main -- project bundle.binpb --top 1,2,3 -o lean.binpb
moon run cli/src/main -- split bundle.binpb --records-per-chunk 3000 -o part
moon run cli/src/main -- plugin --list
moon run cli/src/main -- plugin --plugin analytics --method heatmap bundle.binpb --report heatmap.binpb
```

也可直接通过 moonx 运行：

```sh
moonx ani-uni/dan-any/cli/src/main@<version> detect <file>
```

共有 10 个子命令：

| 子命令 | 作用 |
|---|---|
| `detect` | 按文件识别格式；`--platform`/`--adapter`/`--group`/`--codec` 收窄，`--slow` 允许慢速全量，`--progress` 显示进度。`--group` 按给定 adapter 列表保序检测。 |
| `import` | 导入为 DanmakuBundle。`--platform`/`--adapter`/`--codec` 指定输入，`--attachment none\|original\|normalized` 控制原始附件策略，`--dedupe` 显式去重，`--seed` 指定 ID 种子。 |
| `export` | 导出目标格式；`--adapter` 缺省或 `auto` 时按 bundle 来源自动选择输出 adapter。 |
| `convert` | 输入文件直接转目标格式；`--to` 必填，`--from auto\|platform:<p>\|group:id1,id2\|ID` 选择输入。 |
| `merge` | 合并两个或更多 DanmakuBundle；`--dedupe` 在合并后再去重。 |
| `validate` | 校验全部记录，输出 JSON 摘要。 |
| `summary` | 字节级摘要（不解码 bundle）；`--include position,advanced,authors` 按需扫描内部字段。 |
| `project` | 按字段号投影 bundle 字节；`--top`/`--record`/`--origin`/`--link` 为逗号分隔字段号，空表示全保留。 |
| `split` | 按记录数分片；`--records-per-chunk` 与 `-o` 输出前缀必填，`--mode records-only\|full-metadata`。 |
| `plugin` | 调用内置插件；`--list` 列出清单（JSON），否则 `--plugin ID` + `--method NAME`，可选 `--config`、`--report`、`-o`。 |

`import`/`export`/`convert`/`merge`/`project` 的默认输出是 **stdout 原始二进制字节**，`-o` 指定输出文件；
`--hex` 让 stdout/文件输出十六进制文本。这使 Unix 管道可直接组合，例如：

```sh
moon run cli/src/main -- import in.xml | moon run cli/src/main -- export - -o out.json
```

`detect` 按文件识别格式；`import` 未指定 `--adapter` 时先检测再解析。`export` 未指定 `--adapter`
（或指定 `auto`）时按 DanmakuBundle 来源自动选择输出 adapter。`convert` 走 core 的统一
`import → export` 编排。`merge` 默认保留全部记录与来源；同 `record.id` 但 digest 不同则报错。
`import`/`convert` 的 `--seed <u64>` 指定 record ID 生成种子，缺省由输入字节派生（不同文件不会撞 ID）；
`created_at_ms` 是真实时间，不受种子影响。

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
`BinaryInput` 只接受这些原生二进制来源（不接受普通对象，避免静默 `JSON.stringify`）；
`File` 的文件名参与格式识别收窄。失败时抛 `DanAnyError`，其 `code` 是 ABI 状态码、
插件状态码或 `"INVALID_INPUT"` / `"UNSUPPORTED"` / `"NOT_REGISTERED"`，`phase` 与
`details` 给出上下文。

主入口不内置任何 adapter；用 `client.use(...)` 一次性注册组件模块即可，之后调用
`import`/`convert`/`export` 不需要再传 `adapters`，也无需知道 `dan_any.transformer.*` id：

```js
import { createClient } from "@dan-uni/dan-any";
import * as bili from "@dan-uni/dan-any/adapters/bili/xml";

const client = createClient();
client.use(bili.component); // 有状态注册：detect/import/export 一次就绪

const bundle = await client.import(file, "dan_any.adapter.bili-xml", { codecHint: "none" });
const out = client.export(bundle, "dan_any.adapter.bili-xml"); // 导出也走注册表
const result = await client.convert(file, { from: "bili-xml", to: "bili-xml" });

// 还可注册多个模块 / 插件；use() 返回 client 本身，可链式调用
client.use([analytics.component, detaolu.component]);
```

`client.use(bili.component)` 从组件的 `component_info()` 自动推导 adapter id 与平台/载体，
并分别注册 detect/import/export handler。需要显式 id 时用 `{ id, component }` 形式。
`registerComponentModule` / `registerAdapter` / `registerPluginModule` 仍是底层注册接口。

批量与字节路径：

```js
const bundleA = await client.import(fileA, "dan_any.adapter.bili-xml");
const bundleB = await client.import(fileB, "dan_any.adapter.bili-xml");

const merged = client.merge([bundleA, bundleB]); // 同步；保留全部记录
const deduped = client.merge([bundleA, bundleB], { dedupe: true });

// 只要字节：不把大批记录解码成 JS 对象。
const bundleBytes = await client.importBytes(file, "dan_any.adapter.bili-xml");
const summary = client.batchSummary(bundleBytes); // 只做顶层计数，默认不扫 position
const ranged = client.batchSummary(bundleBytes, { include: ["position"] });
const advanced = client.batchSummary(bundleBytes, { include: ["advanced", "authors"] });
const recordsOnly = client.projectBatch(bundleBytes, { topLevelFields: [1] });
const leanLinks = client.projectBatch(bundleBytes, {
  topLevelFields: [1, 2, 3], originFields: [1, 2, 3, 7], linkFields: [1],
});
const chunks = client.splitBatch(bundleBytes, { recordsPerChunk: 3000 }); // 默认 recordsOnly
const mergedBytes = client.mergeBytes([bundleA, bundleB]);

const mergedWithProgress = client.merge([bundleA, bundleB], {
  onProgress: (p) => console.log(p.processed, p.total),
});
```

`client.import()` 默认用输入字节 SHA-256 派生 record ID 种子，可用 `{ seed: 123n }` 覆盖；
`createdAtMs` 仍是真实时间，不被种子覆盖。

`importBytes()` 与 `import()` 共用同一导入会话，只跳过最后一步 DanmakuBundle 解码；
`batchSummary()` / `projectBatch()` 在 core 里做 wire 级扫描与字节拷贝，不会在 JS 堆里物化记录。
`projectBatch` 的 mask 为空表示该层全部保留（含未知字段），非空只保留列出的字段号；
`linkFields:[1]` 只保留 `OriginLink.record_id`，丢掉 locator 以缩小统计输入。
`batchSummary(..., { include })` 可选扫描 `position` / `advanced` / `authors`；默认只做顶层计数。
`splitBatch` 默认 `recordsOnly`（每片只含 records），`mode:"fullMetadata"` 会按 record_id
过滤 links/weights/relations，并只复制被引用到的 origins / attachments。`mergeBytes` 与 `merge`
共用 `onProgress` / `progressStepUnits` / dedupe，只是不解码返回值。

`import` 传 `onProgress` 时 FINISH 会走导入 job 框架，把去重/序列化阶段作为可让出的作业；
解析本身仍是一次性整批完成，所以出现的是 `DEDUPE` / `SERIALIZE` 阶段，不是逐条解析进度。
`merge` 传 `onProgress` 时按输入批次分片让出并给出真实百分比；不传时仍是单次
`mergeBundles` ABI 调用。三个可分片接口（`export` / `plugin` / `merge`）的
`progressStepUnits` 缺省为 `"auto"`。

`detect` / `import` / `convert` 均为异步（返回 Promise，因为读 `File`/`Blob` 字节是异步的）；
两个包的调用方式一致。`convert` 走 core 的统一 `import → export` 编排，adapter 由
`client.use()` 注册的组件提供，无需在调用处重复注入。`./adapters/catalog` 子路径导出
`adapterCatalog`（id / 子路径 / 中文名 / 扩展名 / MIME / canExport），由
`scripts/packages-manifest.json` 生成，宿主无需维护对照表。`./adapters/all` 子路径只是
"该包在发行版本中包含全体 adapter"的可用性标记，不导出注册表数组。

### 插件调用

所有插件统一使用 `PluginRequest/PluginResponse`：`config` / `payload` 必须是按插件 proto
用 `toBinary` 编码的 `Uint8Array`。函数式子路径的 `callPlugin` 返回 `{ bundle?, report? }`
（只有实际产出的字段才出现，无报告的 method 返回 `report: undefined`，不抛错）：

```js
import { callPlugin, PLUGIN_ID, PLUGIN_METHODS } from "@dan-uni/dan-any/plugins/federation-dedupe";
import { FederationDedupeConfigSchema, FederationDedupeReportSchema } from "@dan-uni/dan-any/gen/dan_any/v3/federation_dedupe_pb";

const { bundle, report } = callPlugin(
  PLUGIN_ID, "dedupe",
  FederationDedupeConfigSchema, { selfInstanceId: "instance-a" },
  bundleBytes,
  FederationDedupeReportSchema,
);
```

`PLUGIN_METHODS` 给出每个 method 的 config/report 消息名；client 式通道用
`client.use(analytics.component)` 后 `client.plugin(PLUGIN_ID, method, configBytes, bundleBytes)`，
返回完整的 `PluginResponse`。导入期自动去重（namespace = adapter_id）写入
`DanmakuBundle.dedupe_report`；跨批次去重由宿主持久化 `./core/processing` 的
`extract_dedupe_keys` / `filter_by_keys` 返回的键。`createClient()` 同步返回 client；
根入口与子路径都导出 `ready`（已完成的 Promise），`await createClient()`、`await ready`
的写法在两个包里通用。错误统一以 `DanAnyError` 抛出。

### 流式会话

`client.createStream(adapterId, options)` 是独立于整批 `import` 的 FRAMES 路径：用
`stream.push(chunk)` 逐块喂入，`finish()` 得到记录数，`pull()` 取出 bundle 字节，`close()` 释放。
`onProgress` 在每块 PUSH 后给出 `readBytes`/`totalBytes` 与阶段快照；宿主随机读存储可通过
`byteStore` 注入（WASM full 包不支持，改用逐块推送或 JS 包）。

## WebAssembly（`@ani-uni/dan-any`）

```sh
./scripts/build-npm.sh            # 推荐：自动生成代码 + 两个 npm 包
./scripts/build-wasm.sh           # → bindings/wasm/moonbit-dist/{dan-any.wasm,full/*.wasm}
./scripts/build-exports.sh        # core/adapters/plugins 子路径的 MoonBit JS 产物
(cd bindings/wasm && vp install && vp pack)  # npm 包 → bindings/wasm/dist
```

包内是一个 `full` 组合包（核心 + 全部内置适配器与插件），**零样板**：初始化后直接调用，
无需注册组件、无需传 `adapters`。`createClient()` 是异步的（初始化 wasm），其余 API 与 JS 包一致：

```js
import { createClient } from "@ani-uni/dan-any";

const client = await createClient();
const result = await client.convert(file, { to: "ddplay-json" }); // 内置 ddplay-json 适配器
const bundle = result.bundle; // DanmakuBundle
```

`detect` / `import` / `convert` 同样可用，内置组件按 id 或裸 slug 解析。错误统一抛 `DanAnyError`；
`BinaryInput`、`createStream` 的 FRAMES 路径、`callPlugin` 返回 `{ bundle?, report? }`、
`DanmakuBundle` 等都与 JS 包一致。与 JS 包的差别：`createClient()` 异步；子路径的同步函数
前要先 `await ready`；不支持宿主自定义组件与宿主 `byteStore`。
进度与 JS 包共用一份定义：`client.progress()` / `client.onProgress(cb)` 能读到正在运行的操作、
阶段与计数；可分片导出/合并/插件在传 `onProgress` 时按 `progressStepUnits`（缺省 auto）让出。
Vite 6/7 的开发模式需要 `optimizeDeps.exclude: ["@ani-uni/dan-any"]`。
`target`、`ready`、能力边界与底层标量 ABI 见 `bindings/wasm/README.md`。

## 贡献

见 `CONTRIBUTOR.md`。

## 许可

`LGPL-3.0-or-later`
