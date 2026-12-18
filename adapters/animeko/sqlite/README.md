# animeko-sqlite adapter

Animeko 本地 Room SQLite 数据库（`animeko.db`）只读适配器，读取 `danmaku` 表的弹幕行；官方无弹幕导出功能，这是唯一本地载体。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.animeko-sqlite` |
| platform | `animeko` |
| carrier | `sqlite` |
| format_version | `None` |
| source | `None` |
| format_string() | `animeko.sqlite` |

detect 命中依据：前 16 字节为 SQLite 魔数 `SQLite format 3\0`，且 `sqlite_master` 中有 `danmaku` 表（表列从 `CREATE TABLE` 语句解析，缺任一必需列报 `MalformedInput`）。WAL 模式库可用 `with_wal(bytes)` 传入副文件读取未 checkpoint 的最新快照；未提供时仅记 note。

## 源格式字段 → v3 映射

`danmaku` 表列（v18–v29 恒定 10 列）逐列映射：

| 源列 | v3 目标 |
|---|---|
| `id` (TEXT PK) | `DanmakuRecord.id` + `source_danmaku.id`；空/缺失时由 `RecordIdProvider` 生成记录 ID、不设置 `source_danmaku`（`None`），`origin_id_v1` 使用内容摘要退化材料 |
| `senderId` | `author.id{domain="animeko"}`；空 → `anonymous` |
| `content_playTimeMillis` | `time.position_ms`（整数直取；负数/超 uint32 置空并记 FieldLoss） |
| `content_color`（RGB int） | `appearance.font.color_argb = 0xFF000000 \| 低24位` |
| `content_text` | `content.body = Text`（空文本整条跳过 + FieldLoss） |
| `content_location` | `NORMAL` → SCROLL_RTL、`TOP` → TOP、`BOTTOM` → BOTTOM；非法整条跳过 |
| `subjectId` + `episodeId` | `source_media.media_id = "{subjectId}:{episodeId}"` |
| `serviceId` / `presentationServiceId` | `animeko.source` 扩展（后者是外显来源平台，不冒充 Author.domain） |
| 整行 | `animeko.raw`（列名→原值 JSON，保形态与未建模列） |
| WAL 使用时 | `animeko.wal`（`{"wal":true}`），WAL 字节作为第二个 `BlobAttachment` |

明确不映射到标准语义的字段：`serviceId`（实际拉取 provider）与 `presentationServiceId`（外显来源，如 Animeko/Baha/Bilibili/Dandanplay/Acfun/Tucao）只进扩展，不进 `Author.domain`（DB 不携带原平台弹幕/作者 ID）；无 `send_time`/`size_px`/`opacity`/`bold`/WeightSignal 列（格式不提供，不伪造）；Null/Blob 单元格不写进 raw JSON（Blob 仅以占位描述保留）。

## 扩展载荷字段

| payload_type | 内部键与含义 |
|---|---|
| `animeko.raw` | 整行 `{列名: 原值}`（Null 列省略；Blob → `<blob N bytes>`） |
| `animeko.source` | `subjectId` / `episodeId` / `serviceId` / `presentationServiceId` |
| `animeko.wal` | `wal: true`（仅 `with_wal` 提供副文件时出现） |
| `dan_any.upgrade.tip` | core 归属；v1/v2 升级产物标记（本适配器只读、无内嵌还原路径） |

## 导出与有损标记

本适配器只读，**没有 transformer，不提供导出**：Room `danmaku` 表带复合外键，产物无法被 Room 直接接受，导出不是目标。因此不写 `dan_any` 载体，也不存在重导入的 `LossyReimportRejected` 路径。

保真方面：整库主文件字节（及可选 WAL 副文件）整块进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal（rowid 序）定位；整行 raw + 来源列进扩展 → EXACT_SEMANTIC；空文本/非法 `location`/非法时间 → FieldLoss + 记录级 PARTIAL。WAL 模式未提供副文件时，note 明确提示未 checkpoint 的数据不在本次导入内。
