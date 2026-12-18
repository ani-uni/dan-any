# lanerc-json adapter

源格式：Lanerc 弹幕 JSON，`{"old_barrages":[{"id":..,"second":秒,"content":"..","position":0|1|2,"bcolor":".."}],"new_barrages":[...]}`；响应可经最多 4 层 `.data` 对象包裹。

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
| `old_barrages[i]` / `new_barrages[i]` | 依次导入，记录原始 `bucket`（`old`/`new`）；跨数组按非空 `id` 去重（保留首个） |
| 元素 `id`（number/string） | `DanmakuRecord.id`、`source_danmaku.id`、`origin_id_v1` 的 `danmaku_id`、`dan_any.platform_id` 扩展；空/缺失时记录 id 由 `RecordIdProvider` 生成 |
| 元素 `second`（秒，number/string） | `time.position_ms`（十进制精确解析、最近毫秒半值远离零）；负数/非法/越界记 `FieldLoss` 并跳过该条 |
| 元素 `content` | 去除首尾空白后非空 → `content.body.Text`；缺失/非字符串/空白记 `FieldLoss` 并跳过该条 |
| 元素 `position` 0/1/2 | `PLACEMENT_SCROLL_RTL` / `PLACEMENT_TOP` / `PLACEMENT_BOTTOM`；缺失/null 默认滚动；其它非空值记 `FieldLoss` 并回退滚动 |
| 元素 `bcolor` | `#AARRGGBB`/8 位 hex → `color_argb` 完整 ARGB，`alpha < 0xFF` 时 `opacity = (alpha*100+127)/255`；`#RRGGBB`/6 位 hex → 不透明；JSON 数字 `0..0xFFFFFF` → 不透明；缺失/非法回退 `0xFFFFFFFF`（非法非空值记 `FieldLoss`） |
| 元素 `dan_any` | 反向转换载体：`"lossy"` → `AdapterError::LossyReimportRejected`；hex → 解码 `DanmakuRecord` 并复核 `content_digest` 后无损还原 |
| 文件整体字节 | `DanmakuBundle.attachments` 的 `BlobAttachment`（`EXACT_BYTE`，sha256） |
| 元素序号 | `OriginLink` 的 `RecordLocator.Ordinal`（`old_barrages` 在前、`new_barrages` 在后） |
| 适配器配置 `media_id` | 非空时写入 `source_media` 并参与 `origin_id_v1` |

格式无作者、字号、发送时间、weight 字段：`author = {domain:"lanerc", id:"anonymous"}`、`size_px = None`、`send_time = None`、不发 `WeightSignal`。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `lanerc.extra` | `{"bucket":"old"|"new","position":…,"bcolor":…,"id":…}`：保留源字段原始 JSON 值（导出优先回放） |
| `dan_any.platform_id` | 标准载荷：源 `id` 的 UTF-8 字节（仅 `id` 非空时写入） |

载荷 version 均为 `1U`；`lanerc.extra` 的 `data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出形态：`{"dan_any":{client,impl,version,transformer,transformer_version,data},"old_barrages":[...],"new_barrages":[...]}`；客户端信息 `data` 取首个来源媒体编号，缺省 `"0"`。
- 原生 lanerc 记录（`origin.platform="lanerc"` 且 `origin.format="lanerc.json"`）：按 `lanerc.extra` 还原 `bucket`（`"old"` → `old_barrages`，否则 `new_barrages`）、`bcolor`、`position`、`id`；不写逐条 `dan_any`。
- 跨格式/无来源记录：进入 `new_barrages`；`second` 为毫秒换算的最短十进制秒数；`position` 由 `Placement` 映射为 0/1/2；`bcolor` 格式化为 `#RRGGBB`（`opacity < 100` 时 `#AARRGGBB`）；`id` 写记录 id。
- 跨格式记录 `dan_any`：`Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原）；`Lossy` 写 `"lossy"`（重导入抛 `AdapterError::LossyReimportRejected`）；`Pure` 模式省略根级与逐条 `dan_any`。
- 配置：`AdapterExportOptions.embed_mode` 支持 `EMBED` / `LOSSY` / `NONE`（`Pure`）；`AdapterImportOptions.media_id` 注入媒体编号。
