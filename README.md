# dan-any

跨语言弹幕数据与转换框架：以 Protobuf（`dan_any.v3.DanmakuBundle`）为统一数据契约，提供原生 CLI、JavaScript（`@dan-uni/dan-any`）与 WebAssembly（`@ani-uni/dan-any`）三种使用形态，支持多平台弹幕解析、互转、合并、字节级批处理与插件扩展。

## 核心能力

- **格式解析与互转**：内置 38 个适配器覆盖主流弹幕平台、播放器、字幕与分隔文本格式；统一解析器自动处理 gzip / zlib / deflate / brotli 解压与 UTF-8 BOM / UTF-16LE/BE 文本编码归一化，支持导入为标准 `DanmakuBundle`、导出为目标格式或一步直接转换。
- **高保真与来源追踪**：保留样式（滚动/顶/底/高级/渐变/透明度等）、权重信号、原始字节附件与来源链接，同时记录有损映射信息。
- **导入期去重与跨批合并**：导入后在同一适配器命名空间内按 `(adapter_id, platform, platform_id)` 与 `(adapter_id, content_digest)` 去重；`merge` 支持合并多个 `DanmakuBundle`（`dedupe=true` 时同步合并跨格式同 `(platform, platform_id)` 弹幕）。同平台溯源重复弹幕**优先保留信息更全的条目**（原生高保真 > 内嵌还原 > 有损重导入），并在合并时**互补缺失字段**、合并来源与重绑权重信号。
- **兼容性有损标记与重导入防护**：当以 `ExportEmbedMode.NONE`（关闭显式 `dan_any` 版本字样）发生有损转换或经 Lite 导出时，默认注入一条无 JSON、`|` 分隔纯文本独立标记弹幕（`DANANY|1|<ver>|<mode>|<slug>|<sources>|<check8>`）；重导入遇到合法 `DANANY|1|` 标记直接放行、自动剥离该条目并诚实标注 `FIDELITY_PARTIAL` 与 `dan_any.lossy_reimport`；遇到损坏标记或裸 `dan_any="lossy"` 则默认拒收，需显式传入 `allow_lossy_reimport=true` 才准许导入。
- **字节级批处理（零解码）**：`batchSummary` / `projectBatch` / `splitBatch` 直接在 Protobuf wire 层扫描与切片，无需在宿主堆中物化海量弹幕对象。
- **可插拔插件体系**：所有插件共用 `PluginRequest` / `PluginResponse` 协议，支持函数式子路径直调与 `client.plugin(...)` 双通道；耗时操作支持分片让出与统一进度回报。
- **多形态同源一致**：CLI、JS 包、WASM-GC 与 WASM 线性内存共用同一核心实现，同等输入产物逐字节一致。

## 支持格式

每个适配器位于 `adapters/<platform>/<carrier>/`（各自附有字段映射文档）；第三方适配器可参考 `templates/adapter-package/`。

| 分类 | 适配器（`dan_any.adapter.<id>`） | 载体 | 导出 |
|---|---|---|---|
| **视频平台** | 哔哩哔哩 `bili-xml` / `bili-pb` / `bili-pb-bstar` | XML / PB | 双向 |
| | 哔哩哔哩 `bili-pb-command`（互动弹幕） / `bili-json-up`（创作中心） | PB / JSON | 仅导入 |
| | 爱奇艺 `iqiyi-xml` / `iqiyi-pb` | XML / PB | 双向 |
| | 腾讯视频 `tencent-json` / `tencent-pb` | JSON / PB | 双向 |
| | 优酷 `youku-json`、芒果TV `mgtv-json`、搜狐视频 `sohu-json`、乐视视频 `leshi-json` | JSON | 双向 |
| | 西瓜视频 `xigua-json` / `xigua-pb` | JSON / PB | 双向 |
| | 咪咕视频 `migu-json`、人人视频 `renren-json`、红果短剧 `hongguo-json` | JSON | 双向 |
| | 埋堆堆 `maiduidui-json`、韩剧TV/韩小圈 `hanjutv-json`、爱壹帆/酷播 `aiyifan-json`、Lanerc `lanerc-json`、5dm `5dm-json`、囧次元 `jcy-json`、动漫共和国 `dongmanguo-json` | JSON | 双向 |
| | 巴哈姆特動畫瘋 `baha-json`、吐槽弹幕网 `tucao-xml` | JSON / XML | 双向 |
| **弹幕库 / 客户端** | 弹弹Play `ddplay-json`、Animeko `animeko-json` | JSON | 双向 |
| | Animeko 本地数据库 `animeko-sqlite` | SQLite | 仅导入 |
| | VOD（海洋CMS / XYPlayer）`vod-json` | JSON | 双向 |
| **播放器 / 字幕** | DPlayer `dplayer-json`、ArtPlayer `artplayer-json` | JSON | 双向 |
| | ASS / SSA 字幕 `generic-ass`（含碰撞布局、SSA v4 与矢量绘图过滤） | ASS | 双向 |
| | 通用分隔文本 `generic-delimited`（CSV / TSV / `\|`，支持 `#` 注释与 `HH:MM:SS.mmm`） | CSV/TSV | 双向 |
| **DanUni 标准格式** | `danuni-v3-bundle`、`danuni-v2-json`、`danuni-v2-pb` | PB / JSON | 双向 |

## 内置插件

| 插件（`plugins/<name>`） | 作用 |
|---|---|
| `timeline` | 前置广告裁剪、区间切片、分段拼接、有符号偏移、线性/百分比缩放与负值策略 |
| `detaolu` | 真正则/字面量规则解析、过滤、滑动窗/固定桶/微容差去重、计数后缀、点赞求和、渐变继承 |
| `analytics` | 时间轴热力图、每日热力分布、高频内容计数与字段分布统计 |
| `curation` | 跨来源 ID 匹配与时间轴对齐建议；支持直接输入多批 `DanmakuBundle` 自动文本投票发现跨源时间轴偏移与匹配建议 |
| `transform` | 均匀采样、位置折叠、去色/色板/预设渐变皮肤、按平台强染与点赞热度角标 |
| `watermark` | 可见混淆水印 + 零宽字符 HMAC-SHA256 溯源注入、校验与剥离，并与 `Provenance`（`OriginMeta`/`OriginRecord`/`OriginLink`/`PreservationReport`）联动记录与反查上游来源 |
| `script-convert` | 独立可选简繁字形转换，支持宿主自定义短语覆盖，不增大默认包体 |
| `federation-dedupe` | DanUni 联邦实例间按内容摘要避免重复缓存外部弹幕 |
| `native-downgrade` | 按平台依赖注入各适配器降级函数，将 `content.native` 高级弹幕投影为纯文本或有限富文本（支持按需 tree-shake 或 `adapters/all` 总打包表） |
| `weight-formula` | 按配置从权重信号扩展计算 `0..1` 归一化权重，并提供 `extract_like_counts` 统一提取各平台点赞数 |

`plugins/all` 一次汇总全部内置插件组件；校验、基础过滤与跨批去重键提取位于 `core/dan-any-core/processing`。

## 安装与选型

| 形态 | 适用场景 | 特点 |
|---|---|---|
| **WebAssembly**（`@ani-uni/dan-any`） | 浏览器 / Node 开箱即用、需要无损归档与插件 | `full` 组合包，内置全部适配器与插件，零注册样板；自动选择 `wasm-gc` 或回退线性内存 `wasm` |
| **JavaScript**（`@dan-uni/dan-any`） | 按需加载单适配器、需要注册自定义组件或 `byteStore` | 体积可按子路径裁剪；通过 `client.use(...)` 注册所需组件 |
| **实时轻量引擎**（`@dan-uni/dan-any/lite` / `@ani-uni/dan-any/lite`） | 实时 API、边缘运行时（Workers）、低性能/低内存设备 | 零 `@bufbuild/protobuf`、零 DOM 树；覆盖全部 38 适配器与 35 导出格式，支持对象直通、`DLT2` 零拷贝列式视图、一步直出、后处理与分块回调 |
| **CLI**（`ani-uni/dan-any/v3`） | 本地批处理、脚本管道、最高吞吐 | 静态链接全部内置适配器与插件，默认 stdout 输出原始字节以便管道串联 |

```sh
# 选用其一安装（pnpm / vp / npm / bun 均可）
pnpm add @ani-uni/dan-any    # WebAssembly（内置全部适配器与插件）
pnpm add @dan-uni/dan-any    # JavaScript（按需引入适配器与插件）
```

## 快速开始

### 1. WebAssembly（`@ani-uni/dan-any`，零样板）

```js
import { createClient } from "@ani-uni/dan-any";

const client = await createClient(); // 自动选择 wasm-gc / wasm

// 一步转换（内置适配器可写完整 ID 或裸 slug）
const { bytes, bundle } = await client.convert(file, { to: "ddplay-json" });

// 或先导入再导出
const imported = await client.import(file, "bili-xml");
const assBytes = client.export(imported, "generic-ass");
```

- 与 JS 包共用一套 Client API 与错误类型 `DanAnyError`。
- 差别仅在于：`createClient()` 异步；调用子路径里的同步函数前需先 `await ready`；不支持自定义组件注册与宿主 `byteStore`。
- Vite 6 / 7 开发模式需配置 `optimizeDeps: { exclude: ["@ani-uni/dan-any"] }`；Vite 8 与 Node（≥ 20.16 / 22.3）零配置。
- `target` 选项、环境注入与非 JS 宿主标量 ABI 见 [bindings/wasm/README.md](bindings/wasm/README.md)。

### 2. JavaScript（`@dan-uni/dan-any`，按需加载）

```js
import { createClient } from "@dan-uni/dan-any";
import * as biliXml from "@dan-uni/dan-any/adapters/bili/xml";
import * as ddplay from "@dan-uni/dan-any/adapters/ddplay/json";
import * as analytics from "@dan-uni/dan-any/plugins/analytics";

const client = createClient();
client.use([
  biliXml.component,
  ddplay.component,
  { id: analytics.PLUGIN_ID, component: analytics.component },
]);

const bundle = await client.import(file, "dan_any.adapter.bili-xml", { codecHint: "none" });
const out = client.export(bundle, "dan_any.adapter.ddplay-json");
const result = await client.convert(file, { from: "bili-xml", to: "ddplay-json" });
```

- `client.use(...)` 对适配器组件自动推导 ID 并一次性注册 detect / import / export 能力；插件组件传入 `{ id: plugin.PLUGIN_ID, component: plugin.component }`。
- `BinaryInput` 接受 `string` / `File` / `Blob` / `ArrayBuffer` / `ArrayBufferView` / `Uint8Array`（`File` 的文件名参与格式识别收窄；拒绝普通对象以避免静默序列化）。
- `detect` / `import` / `importBytes` / `convert` 返回 Promise；`createClient()` 在 JS 包同步返回，同时根入口与所有子路径均导出 `ready`（已完成的 Promise），方便与 WASM 包共用 `await ready` / `await createClient()` 写法。
- `./adapters/catalog` 导出完整格式元数据（ID / 子路径 / `shortFormat` / `payloadKind` / 扩展名 / MIME / `canExport` / `importOptions` / `exportOptions`）与 `resolveAdapterEntry` / `pluginCatalog`；`./lazy` 提供按需动态加载器；根入口导出运行时探测 `detectRuntimeProfile` / `selectRecommendedBackend` 等辅助函数；`./adapters/all` 为全量包可用性标记。详细接口说明见 [bindings/js/README.md](bindings/js/README.md)。

### 2.5 实时轻量引擎（`./lite`，零 Protobuf / 低延迟）

当业务只需实时规范化与格式互转（不依赖无损 `OriginRecord` / 附件 / 插件链）时，可直接导入双包对称的 `./lite` 子入口：

```js
// JS 包（Workers / Node / 浏览器；与 Full 完全对称的独立子路径按需加载）
import { createLiteClient } from "@dan-uni/dan-any/lite";
import * as tencent from "@dan-uni/dan-any/lite/adapters/tencent/json";
import * as biliXml from "@dan-uni/dan-any/lite/adapters/bili/xml";
import * as scriptConvert from "@dan-uni/dan-any/lite/plugins/script-convert";
import * as detaolu from "@dan-uni/dan-any/lite/plugins/detaolu";

const lite = createLiteClient().use([
  tencent.component,
  biliXml.component,
  scriptConvert.component,
  detaolu.component,
]); // 或从 "@dan-uni/dan-any/lite/all" 导入 liteAll 一次性加载全量
const records = lite.importObject(parsedTencentJson, "tencent-json");
const { records: cleaned } = lite.runPipeline(records, [
  { pluginId: "script-convert", method: "apply", config: { direction: "simplified" } },
  { pluginId: "detaolu", method: "apply", config: { blockedWords: "刷屏", dedupe: true } },
]);
const xmlText = lite.exportText(cleaned, "bili-xml", { biliXmlLegacyP8: true, embedMode: "lossy" });

// WASM 包（独立轻量 dan-any-lite.{gc.,}wasm，异步初始化后内置全量，亦提供对称 ./lite/* 子路径）
import { createLiteClient as createWasmLiteClient } from "@ani-uni/dan-any/lite";

const wasmLite = await createWasmLiteClient();
const cols = wasmLite.importColumns(rawBytes, "bili-pb"); // Uint32Array / Int32Array 零拷贝视图
const outXml = wasmLite.convertText(rawBytes, { to: "bili-xml" }); // 省略 from 自动识别格式
```

- 统一 13 字段 `LiteRecord`：`id`、`positionMs`、`placement`（与 Full 对齐的 `Placement` 枚举：`1=SCROLL_RTL / 2=SCROLL_LTR / 3=TOP / 4=BOTTOM`）、`colorRgb`、`gradEndRgb`、`likeCount`（内置 13 平台点赞直出，免 `weight-formula` 二次解码）、`fontSize`、`opacity`、`sendTime`、`author`、`text`、`sourceTag`、`flags`。
- 子路径与 Full 完全对称：`./lite`（轻量核心空容器，零 MoonBit/Protobuf）、`./lite/adapters/<platform>/<format>`（38 个独立适配器/导出器）、`./lite/adapters/all`、`./lite/plugins/<name>`（8 个独立插件：`analytics`、`curation`、`detaolu`、`native-downgrade`、`script-convert`、`timeline`、`transform`、`watermark`）、`./lite/plugins/all`、`./lite/all`；另提供零依赖 `./runtime` 子路径（`detectRuntimeProfile` / `isMemoryUnderPressure` / `selectRecommendedBackend`，`memoryLimitMB` 与 `heapLimitMB` 独立判定）。
- 覆盖全部 38 个适配器与 35 个可导出格式，并与 Full 管道保持语义同步门禁（`./scripts/check-lite-sync.sh` + `interop/lite-parity.test.ts`）。
- 严格隔离 Full 依赖：打包产物不含 `@bufbuild/protobuf`、`DanmakuBundleSchema` 与 `dan-any-full`，并附带完整 `@__PURE__` 注解支持下游 bundler 按需 tree-shaking。

### 3. 适配器与导出配置（按次传参）

导入与导出均支持按次传入 Protobuf 配置字节（并发安全，无共享状态串扰），JS 包与 WASM 包签名完全一致、产物逐字节一致：

- **ASS 导出配置**（`dan_any.v3.AssOptions`，位于主包 `ass` 命名空间及 `./adapters/generic/ass` 子路径）：支持分辨率、字体、字号与 `AssFontSizeMode`（`FALLBACK` / `OVERRIDE` / `SCALE`）、粗体、不透明度（含 `0` 全透明）、浮点 `outline`/`shadow`、`line_gap`、`side_margin`、`bottom_reserve_px`、`scroll_area`、`top_area`、`bottom_ignore_reserve`、滚动/固定时长、`max_delay_ms`、`drop_overflow`、`include_raw`，以及 `referenceHeight` 基准画布高度自适应缩放（按 `play_res_y / reference_height` 缩放字号、描边、阴影、行距、侧边距与底部预留），完整字段见 [adapters/generic/ass/README.md](adapters/generic/ass/README.md)。
- **通用适配器 / 转换器配置**（`dan_any.v3.AdapterImportOptions` / `AdapterExportOptions`，位于主包 `adapterOptions` 命名空间及各适配器子路径）：
  - 导入侧：`mediaId`（为无内嵌媒体 ID 的 24 个平台适配器注入 `OriginRecord.source_media` 与 `origin_id`，如 `ddplay-json` 的 `episodeId`、`artplayer-json`/`dplayer-json` 的 `playerId`、`iqiyi` 的 `tvid`）、`allowLossyReimport`（显式准许导入损坏标记或裸 `dan_any="lossy"` 有损产物）、`animeko-sqlite` 的 `wal`/`rowOffset`/`rowLimit`、`danuni-v2-*` 的 `defaultDomain`、`danuni-v3-bundle` 的 `validate`/`instanceId`。
  - 导出侧：`embedMode`（`ExportEmbedMode.EMBED` / `LOSSY` / `NONE` 纯净原生导出，26 个平台转换器）、`lossyMarker`（控制是否在 `NONE` 有损导出时注入 `DANANY|1|` 独立标记条目，默认自动开启）、`skipCommand`（`bili-xml`/`bili-pb`/`bili-pb-bstar`）、`biliXmlLegacyP8`（`bili-xml` 8 字段 `p` 兼容）、`ddplayEmitColorV2`（`ddplay-json` 写出 `color_v2` 渐变）、`defaultDomain`（`danuni-v2-*`）、`title`（`danuni-v3-bundle`）。

```js
import { createClient, create, toBinary, ass, adapterOptions } from "@ani-uni/dan-any";
import * as assAdapter from "@ani-uni/dan-any/adapters/generic/ass";
import * as ddplay from "@ani-uni/dan-any/adapters/ddplay/json";

const client = await createClient();

// 1. 导入 ddplay-json 时注入 episodeId（mediaId），并按指定配置导出 ASS
const importConfig = toBinary(
  adapterOptions.AdapterImportOptionsSchema,
  create(adapterOptions.AdapterImportOptionsSchema, { mediaId: "12345" }),
);
const assConfig = toBinary(
  ass.AssOptionsSchema,
  create(ass.AssOptionsSchema, {
    playResX: 1280,
    playResY: 720,
    fontName: "Microsoft YaHei",
    baseFontSize: 36,
    fontSizeMode: ass.AssFontSizeMode.OVERRIDE,
    outline: 1.333,
    opacity: 80,
    lineGap: 2,
    sideMargin: 4,
    includeRaw: false,
  }),
);
const { bytes } = await client.convert(ddplayJson, {
  from: "ddplay-json",
  to: "generic-ass",
  importConfig,
  exportConfig: assConfig,
});

// 2. 子路径直接传配置对象（内部自动编码）
const bundleBytes = await ddplay.importBytes(ddplayJson, 0n, { mediaId: "12345" });
const assBytes = assAdapter.exportBytes(bundleBytes, { playResX: 1280, playResY: 720, includeRaw: false });
```

### 4. 字节路径、合并与插件

处理大批量弹幕时，推荐全程保持 `Uint8Array`（`DanmakuBundle` 字节），跳过 JS 对象解码开销：

```js
const bytesA = await client.importBytes(fileA, "bili-xml");
const bytesB = await client.importBytes(fileB, "bili-xml");

// 合并（支持 dedupe 与 onProgress 分片进度）
const merged = client.mergeBytes([bytesA, bytesB], {
  dedupe: true,
  onProgress: (p) => console.log(p.processed, p.total),
});

// 零解码摘要 / 字段投影 / 分片
const summary = client.batchSummary(merged);
const detailed = client.batchSummary(merged, { include: ["position", "advanced", "authors"] });
const recordsOnly = client.projectBatch(merged, { topLevelFields: [1] });
const leanLinks = client.projectBatch(merged, {
  topLevelFields: [1, 2, 3],
  originFields: [1, 2, 3, 7],
  linkFields: [1],
});
const chunks = client.splitBatch(merged, { recordsPerChunk: 3000 });
```

- `import` / `importBytes` 默认用输入字节 SHA-256 派生 record ID 种子（可用 `{ seed: 123n }` 覆盖，`createdAtMs` 不受影响）。
- `splitBatch` 默认 `mode: "recordsOnly"`；`mode: "fullMetadata"` 会按 `record_id` 过滤关联项并只复制被引用的 origins / attachments。
- `export` / `merge` / 可分片插件在传入 `onProgress` 时按 `progressStepUnits`（缺省 `"auto"`）分片让出；不传 `onProgress` 则单次调用完成，无额外开销。

#### 调用插件

函数式子路径直接调用（无需构造 client）：

```js
import { callPlugin, PLUGIN_ID } from "@dan-uni/dan-any/plugins/federation-dedupe";
import {
  FederationDedupeConfigSchema,
  FederationDedupeReportSchema,
} from "@dan-uni/dan-any/gen/dan_any/v3/federation_dedupe_pb";

const { bundle, report } = callPlugin(
  PLUGIN_ID,
  "dedupe",
  FederationDedupeConfigSchema,
  { selfInstanceId: "instance-a" },
  bundleBytes,
  FederationDedupeReportSchema,
);
```

- 无报告的 method 返回 `report: undefined`；`PLUGIN_METHODS` 描述每个 method 的配置与报告消息名。
- 也可通过已注册的 `client.plugin(pluginId, method, configBytes, bundleBytes, options)` 调用，返回完整 `PluginResponse`。
- 多插件管线可用 `client.runPipeline(...)` 在单次 ABI 穿越内按序执行：`steps` 为 `{ pluginId, method, config? }`，`digestMode` 支持 `once_at_end`（末尾统一重算）、`skip_for_view`（跳过展示视图 Digest）与 `every_step`，返回 `{ bundle, stepReports }`。

#### 流式会话（FRAMES）

`client.createStream(adapterId, options)` 提供独立于整批 `import` 的分块路径：通过 `push(chunk)` 逐块喂入，`finish()` 获取记录数，`pull()` 取出 `DanmakuBundle` 字节，`close()` 释放资源；JS 包支持通过 `byteStore` 注入宿主随机读存储。

### 5. CLI

通过 `moon run` 或 `moonx` 运行：

```sh
moon run cli/src/main -- detect <file>
moon run cli/src/main -- import <file> --param episode_id=12345 -o bundle.binpb
moon run cli/src/main -- export bundle.binpb --adapter generic-ass --param play_res_x=1280 --param play_res_y=720 --param include_raw=false -o out.ass
moon run cli/src/main -- convert in.json --from ddplay-json --from-param episode_id=12345 --to generic-ass --to-param base_font_size=40 --to-param font_size_mode=override -o out.ass
moon run cli/src/main -- import danmu.db --adapter animeko-sqlite --param wal=@danmu.db-wal -o bundle.binpb
moon run cli/src/main -- merge bundle1.binpb bundle2.binpb --dedupe -o merged.binpb
moon run cli/src/main -- summary bundle.binpb --include position,advanced,authors
moon run cli/src/main -- project bundle.binpb --top 1,2,3 -o lean.binpb
moon run cli/src/main -- split bundle.binpb --records-per-chunk 3000 -o part
moon run cli/src/main -- validate bundle.binpb
moon run cli/src/main -- adapter --list
moon run cli/src/main -- plugin --list
moon run cli/src/main -- plugin --plugin analytics --method heatmap bundle.binpb --report heatmap.binpb

# 通过 moonx 直接运行已发布版本
moonx ani-uni/dan-any/v3/cli/src/main@<version> detect <file>
```

`import` / `export` / `convert` / `merge` / `project` 默认向 **stdout 输出原始二进制字节**（`-o` 写入文件，`--hex` 输出十六进制），支持直接用 Unix 管道串联：

```sh
moon run cli/src/main -- import in.xml | moon run cli/src/main -- export - --adapter dan_any.adapter.ddplay-json -o out.json
```

| 子命令 | 说明 |
|---|---|
| `detect` | 识别文件格式；`--platform` / `--adapter` / `--group` / `--codec` 收窄，`--slow` 允许慢速全量，`--progress` 显示进度 |
| `import` | 导入为 `DanmakuBundle`；`--attachment none\|original\|normalized`、`--dedupe`、`--seed`；支持 `--config <binpb>` 与可重复 `--param key=value`（值以 `@path` 读取原始文件，`@@` 转义字面 `@`；支持 `media_id` 及各平台别名如 `episode_id`/`epid`/`player_id`/`tvid`、`wal`/`row_offset`/`row_limit`、`default_domain`、`validate`/`instance_id`） |
| `export` | 导出目标格式；`--adapter` 缺省或 `auto` 时按 bundle 来源自动匹配；支持 `--config <binpb>` 与可重复 `--param key=value`（`generic-ass` 支持全部 `AssOptions` 字段，其余转换器支持 `embed_mode`/`embed`、`skip_command`、`default_domain`、`title`） |
| `convert` | 一步格式转换；`--to` 必填，`--from auto\|platform:<p>\|group:id1,id2\|ID`；支持 `--from-config` / `--from-param` 与 `--to-config` / `--to-param` |
| `merge` | 合并两个及以上 `DanmakuBundle`；`--dedupe` 在合并后再去重 |
| `validate` | 校验全部记录并输出 JSON 摘要 |
| `summary` | 字节级摘要（不解码 bundle）；`--include position,advanced,authors` 按需扫描 |
| `project` | 按字段号投影 bundle 字节；`--top` / `--record` / `--origin` / `--link` 留空表示全保留 |
| `split` | 按记录数分片；`--records-per-chunk` 与 `-o` 前缀必填，`--mode records-only\|full-metadata` |
| `plugin` | 调用内置插件；`--list` 列出清单，或指定 `--plugin ID --method NAME`（可选 `--config` / `--report` / `-o`） |
| `adapter` | 查询内置适配器；`--list` 输出全部适配器元信息与 `import_options` / `export_options` 配置能力 JSON 清单 |

### 从源码构建 npm 包

自动生成的代码不入库，构建脚本会自动执行 `./scripts/generate-code.sh`：

```sh
./scripts/build-npm.sh            # 一键生成代码并打包两个 npm 包
```

## Benchmark

测试环境：Intel Core Ultra 5 225H（Linux x86_64）、Node.js v26.15.1、release 模式构建（可运行 `node scripts/bench.mjs` 复现）。

### 1. Full 无损归档引擎 vs Lite 实时轻量引擎（10,000 条弹幕）

样本规模：**10,000 条弹幕**（混合滚动/顶/底、多色、渐变与点赞信号）：
- Bili XML：`1,058.6 KiB`｜Bili PB：`943.4 KiB`｜DDPlay JSON：`960.8 KiB`｜Tencent JSON：`2,649.1 KiB`｜DanmakuBundle：`4,676.2 KiB`

各操作耗时取预热后多次运行的中位数（单位：`ms`，越低越好）：

| 操作（10,000 条弹幕） | Full JS | Full WASM-GC | Lite JS (`./lite`) | Lite WASM-GC (`./lite`) | Lite WASM 线性 (`./lite`) |
|---|---:|---:|---:|---:|---:|
| `import` (bili-xml) | 1,954.0 | 563.8 | 29.3 | 23.6 | **21.5** |
| `import` (bili-pb) | 1,658.3 | 455.2 | 43.5 | **23.1** | 25.3 |
| `import` (ddplay-json) | 1,777.9 | 503.7 | 31.3 | **24.1** | 25.2 |
| `import` (tencent-json bytes) | 2,255.6 | 750.7 | **31.5** | 39.0 | 50.2 |
| `importLiteObject` (tencent-json 对象直通) | — | — | **19.2** | — | — |
| `export` (bili-xml) | 666.0 | 263.7 | **8.4** | 24.5 | 21.8 |
| `export` (ddplay-json) | 1,343.7 | 359.5 | **12.9** | 21.8 | 18.1 |
| `export` (generic-ass) | 1,788.3 | 624.7 | 63.0 | **40.1** | 43.3 |
| `transcode` (tencent → bili-xml) | 4,138.5 | 1,222.5 | 69.2 | **42.3** | 51.2 |
| `processLite` (regex + 分桶 + 变换) | — | — | 89.3 | **57.6** | 85.5 |

### 2. 真实大包实时场景（23,290 条腾讯 JSON）

| 场景（23,290 条腾讯 JSON） | Node 26.15.1 |
|---|---:|
| Lite JS `importLiteObject` | 56.2 ms |
| Lite JS `importLiteChunked`（每块 1,000 条） | 56.1 ms（TTFB `1.43 ms`） |
| Lite JS `exportLite`（→ `bili-xml`） | 28.3 ms |
| Lite WASM-GC `transcodeLite`（→ `bili-xml`） | 123.9 ms |
| Lite WASM 线性 `transcodeLite`（→ `bili-xml`） | 119.8 ms |

### 3. 产物大小与冷启动

| 产物 | 原始大小 | Gzip（level 9） | 说明 |
|---|---:|---:|---|
| JS Lite 全量（`@dan-uni/dan-any/lite`） | 440.9 KiB | **122.0 KiB** | 单文件零外部依赖，支持 `@__PURE__` 按需 tree-shaking；内置全 38 适配器 + 35 导出器 + 完整轻量插件 |
| WASM-GC Lite（`dan-any-lite.gc.wasm`） | 375.0 KiB | **144.5 KiB** | 内置全 38 适配器 + 35 导出器 + 完整轻量插件；冷初始化约 `16.4 ms` |
| WASM 线性 Lite（`dan-any-lite.wasm`） | 463.0 KiB | **195.4 KiB** | 兼容无 WasmGC 环境；冷初始化约 `12.1 ms` |
| JS Full 核心（`@dan-uni/dan-any` 根入口） | 999.8 KiB | 196.4 KiB | 完整 `DanmakuBundle` 与插件框架，按需叠加单适配器 |
| WASM-GC Full（`dan-any-full.gc.wasm`） | 2,162.7 KiB | 777.6 KiB | 内置全 38 适配器 + 10 插件；冷初始化约 `76.2 ms` |
| WASM 线性 Full（`dan-any-full.wasm`） | 2,761.3 KiB | 1,102.8 KiB | 内置全 38 适配器 + 10 插件；冷初始化约 `48.0 ms` |

> 小结：相比 Full 无损归档引擎，Lite 实时轻量引擎在解析、导出与互转热路径上提速 **30–100×**、产物压缩 **5–7×**、冷启动降至 `~12–16 ms`，同时内置正则/白名单/相似度去重、统计热力图、词级繁简、跨源对齐与水印能力；Full 引擎继续服务需要无损还原、`OriginRecord` 溯源、跨批互补合并与全量插件链的归档/分析场景。

## Awesome Projects

- [LogVar 弹幕 API](https://github.com/huangxd-/danmu_api)
- [弹幕守护 BiLiBiLi历史全弹幕+实时监听](https://github.com/HengXin666/BiLiBiLi_DanMu_Crawling)

## 贡献

见 [CONTRIBUTOR.md](CONTRIBUTOR.md)。

## 许可

`LGPL-3.0-or-later`
