# lanerc-json adapter

源格式：Lanerc 弹幕 JSON（官方接口 `app/chat/barragev2?vid=<vod_id>&vod=<集号>` 的 AES 响应解密后；签名/解密/抓取在适配器外完成），`{"old_barrages":[{"id":..,"second":秒,"content":"..","position":0|1|2,"bcolor":"#AARRGGBB"}],"new_barrages":[...]}`；明文响应可经最多 4 层 `.data` 对象包裹。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.lanerc-json` |
| platform | `lanerc` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `lanerc.json` |

Transformer：`dan_any.transformer.lanerc-json`（`format_string()` 同为 `lanerc.json`）。

`detect()` 依据：JSON 根对象（或经最多 4 层 `.data` 解包后的对象）含 `old_barrages` 或 `new_barrages` 数组；字节预筛命中相应键后解析确认。`import_bytes` 对根 `code` 数字 `>=400` 报 `MalformedInput`。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| 根对象 `code`（数字 `>=400`） | `AdapterError::MalformedInput` |
| 根对象（或 `.data` 最多 4 层） | 定位 `old_barrages`/`new_barrages` 数组；至少一个为数组，否则 `MalformedInput` |
| `old_barrages[i]` / `new_barrages[i]` | 依次导入，记录原始 `bucket`（`old`/`new`）；两数组是独立 ID 空间（跨桶同 `id` 可对应不同弹幕），**不跨桶去重**；适配器内不做重复 ID 去重，同桶/跨桶重复 `id` 均按原样保留（由显式 `@processing.import_dedupe` 折叠重复） |
| 元素 `id`（number/string） | 桶限定身份 `<bucket>:<id>` 作为 Lanerc 平台作用域限定 ID，写入 `DanmakuRecord.id`、`source_danmaku.id`、`origin_id_v1` 的 `danmaku_id`、`dan_any.platform_id` 扩展；原始数字/字符串 id 保留在 `lanerc.extra.id`。空/缺失时记录 id 由 `RecordIdProvider` 生成，origin 材料退化用语义内容摘要 + 同摘要出现次序（`digest:<hex>:<occ>`，不受跳过条目前置或容器重排影响）；导出 `id` 归一化为 `null`（空串/非法类型同样归一为 `null`），重导入不把本地生成 id 当官方 id |
| 元素 `second`（秒，number/string） | `time.position_ms`（十进制精确解析、最近毫秒半值远离零）；负数/非法/越界记 `FieldLoss` 并跳过该条 |
| 元素 `content` | 去除首尾空白后非空 → `content.body.Text`；缺失/非字符串/空白记 `FieldLoss` 并跳过该条 |
| 元素 `position` 0/1/2 | `PLACEMENT_SCROLL_RTL` / `PLACEMENT_TOP` / `PLACEMENT_BOTTOM`；缺失/null 默认滚动；其它非空值记 `FieldLoss` 并回退滚动 |
| 元素 `bcolor` | 官方为 `#AARRGGBB` 8 位 hex（实测 alpha 恒 `ff`）→ `color_argb` 完整 ARGB，`alpha < 0xFF` 时 `opacity = (alpha*100+127)/255`；另容忍 `#RRGGBB`/6 位 hex、裸 8/6 位 hex、JSON 数字 `0..0xFFFFFF`（均按不透明 RGB）；缺失/非法回退 `0xFFFFFFFF`（非法非空值记 `FieldLoss`） |
| 元素 `dan_any` | 反向转换载体：`"lossy"` → `AdapterError::LossyReimportRejected`；hex → 解码 `DanmakuRecord` 并复核 `content_digest` 后无损还原 |
| 文件整体字节 | `DanmakuBundle.attachments` 的 `BlobAttachment`（`EXACT_BYTE`，sha256） |
| 元素序号 | `OriginLink` 的 `RecordLocator.Ordinal`（`old_barrages` 在前、`new_barrages` 在后） |
| 适配器配置 `media_id` | 非空时写入 `source_media` 并参与 `origin_id_v1` |

格式无作者、字号、发送时间、weight 字段：`author = {domain:"lanerc", id:"anonymous"}`、`size_px = None`、`send_time = None`、不发 `WeightSignal`。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `lanerc.extra` | `{"bucket":"old"|"new","position":…,"bcolor":…,"id":…}`：保留原始 bucket 与未限定 `id` 等源字段原始 JSON 值（导出优先回放） |
| `dan_any.restored_carrier` | 标准恢复载体标记（唯一判定依据，不依赖 fidelity note）：该来源由内嵌 `dan_any` 恢复（`@dan_any.build_restored_origin` 构造：`source_danmaku=None`、`source_author=None`、无 `dan_any.platform_id`、`origin_id` 使用 `restored:<record.id>`）；二次导出不回放 `lanerc.extra`、按当前记录语义生成外层字段并强制 `id:null`，恢复记录默认进入 `new_barrages`、保留内嵌 `DanmakuRecord.id` 不重写为桶限定 ID；按统一 `resolve_carrier_action` 写内嵌载体（Embed 写 hex、Lossy 写 `"lossy"`、Pure 省略） |
| `dan_any.platform_id` | 标准载荷：桶限定身份 `<bucket>:<id>` 的 UTF-8 字节（仅 `id` 非空时写入） |

载荷 version 均为 `1U`；`lanerc.extra` 的 `data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出形态：`{"dan_any":{client,impl,version,transformer,transformer_version,data},"old_barrages":[...],"new_barrages":[...]}`（官方解密后的载荷形态，不含 code/data 信封）；客户端信息 `data` 取首个来源媒体编号，缺省 `"0"`。
- 每条记录的来源按 Native > Restored > Foreign 选择（`@dan_any.select_primary_origins`），与 origin 挂载顺序无关。
- 原生 lanerc 记录（`origin.platform="lanerc"` 且 `origin.format="lanerc.json"` 且不带 `dan_any.restored_carrier` 标记）：按 `lanerc.extra` 还原 `bucket`（`"old"` → `old_barrages`，否则 `new_barrages`）、`bcolor`、`position`、`id`；不写逐条 `dan_any`。
- 跨格式/恢复记录：进入 `new_barrages`；`second` 为毫秒换算的最短十进制秒数；`position` 由 `Placement` 映射为 0/1/2；`bcolor` 格式化为 `#RRGGBB`（`opacity < 100` 时 `#AARRGGBB`）；`id` 写 `null`（不把外部记录 ID 当 Lanerc 平台 ID，记录 ID 由内嵌载体保留）。
- 跨格式/恢复记录 `dan_any`（`@dan_any.resolve_carrier_action`）：`Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原）；`Lossy` 写 `"lossy"`（重导入抛 `AdapterError::LossyReimportRejected`）；`Pure` 模式省略根级与逐条 `dan_any`。
- 配置：`AdapterExportOptions.embed_mode` 支持 `EMBED` / `LOSSY` / `NONE`（`Pure`）；`AdapterImportOptions.media_id` 注入媒体编号。
