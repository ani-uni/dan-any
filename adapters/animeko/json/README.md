# animeko-json adapter

Animeko（open-ani/animeko）弹幕 REST JSON，即 `GET /v1/danmaku/{episodeId}` 的 `{"danmakuList":[...]}` 响应，也接受仅保存条目的裸数组。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.animeko-json` |
| platform | `animeko` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `animeko.json` |

Transformer：`dan_any.transformer.animeko-json`（`format_string()` 同为 `animeko.json`）。

detect 命中依据：顶层对象含 `danmakuList` 数组，或顶层数组中任一对象含 `danmakuInfo` 对象（扫描而非只看首元素）。媒体编号不在响应里，由 `with_media_id()` 注入。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `id`（UUID） | `DanmakuRecord.id` + `source_danmaku.id`；空/缺失时记录 ID 由 Provider 生成，不设置 `source_danmaku` / `dan_any.platform_id`，`origin_id_v1` 使用内容摘要退化材料，导出写空 `id`（不回退为合成记录 ID） |
| `senderId` | `author.id{domain="animeko"}`；空 → `anonymous` |
| `danmakuInfo.playTime`（毫秒 int） | `time.position_ms`（整数直取；负数/超 uint32 置空并记 FieldLoss） |
| `danmakuInfo.color`（RGB int） | `appearance.font.color_argb = 0xFF000000 \| 低24位`；`-1` 与 `16777215` 都渲染成不透明白 |
| `danmakuInfo.text` | `content.body = Text`（原文不 trim；换行→空格属渲染层行为） |
| `danmakuInfo.location` | `NORMAL` → SCROLL_RTL、`TOP` → TOP、`BOTTOM` → BOTTOM；非法值整条跳过并记 FieldLoss |
| 整个原始 item | `animeko.raw`（保 `-1` 颜色形态与未建模键） |

明确不映射到标准语义的字段：无 `send_time`（`DanmakuInfo` 无时间戳）、无 `size_px`/`opacity`/`bold`（`DanmakuStyle` 是客户端本地配置）、无 WeightSignal（无点赞/权重字段）；`serviceId` 等 DB 列属于 sqlite 载体，不在此 JSON 语义内。

## 扩展载荷字段

| payload_type | 内部键与含义 |
|---|---|
| `animeko.raw` | 整个原始 item（JSON 对象），导出优先回放其中的 `danmakuInfo.color`/`location` 原值 |
| `dan_any.restored_carrier` | `carrier`：标记标准语义来自 `dan_any` 内嵌载体 |

## 导出与有损标记

Transformer 输出与官方响应同构：`{"danmakuList":[{id,senderId,danmakuInfo:{playTime,color,text,location}}, ...],"dan_any":{客户端信息}}`。`id` 取 `source_danmaku.id`，`senderId` 取 Author.id（`anonymous` → 空串），`playTime` 缺失时不写键（不伪造 0），`color`/`location` 优先回放 raw 原值，`text` 按 Text/Native 取原文（RichText → 空串）；SCROLL_LTR 折叠为 `NORMAL`（记导出损失）；`send_time`/字号/透明度无载体。

`dan_any` 字段：原生 animeko 来源直接还原、不写载体；无来源/内嵌还原标记时默认 Embed 写 `dan_any=hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原），Lossy 模式写 `dan_any="lossy"`；v1/v2 升级产物且运行时检出有损强制写 `"lossy"`。重导入遇到 `dan_any="lossy"` 抛 `AdapterError::LossyReimportRejected`。原始字节整块进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal 定位。
