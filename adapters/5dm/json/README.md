# 5dm-json adapter

源格式：5dm 弹幕 JSON，根对象为 `{"code":0,"data":[...]}` 或 `{"records":[...]}`（`code` 为 `0` / `"0"` 或缺省），条目兼容数组五元组与对象两种形态。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.5dm-json` |
| platform | `5dm` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `5dm.json` |

`detect()` 依据：JSON 根为对象、无 `comments` 键、`code` 为 `0` / `"0"` 或缺省，且满足以下任一条件：`records` 为数组；`data` 为非空数组且至少一个对象条目同时含 `time`/`progress` 与 `text`/`content`；`data` 为非空数组且至少一个至少 5 段数组条目的 type 为 `right`/`scroll`/`top`/`bottom` 字符串或 color 为 `#`/`rgb`/`rgba` 开头字符串。纯数值五元组不命中（显式导入仍接受）。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| 根 `code` | 闸门：非 `0` / `"0"` → `MalformedInput` |
| 数组 `[time, type, color, user, text]` | 各字段映射如下；第 6 段为内嵌载体 |
| 对象 `time` / `progress` | `time.position_ms`（十进制秒精确解析，非法/负值/越界跳过 + `FieldLoss`） |
| 对象 `type` / `position`、数组 `[1]` | `0`/`"0"`/`"right"`/`"scroll"` → `PLACEMENT_SCROLL_RTL`；`1`/`"1"`/`"top"` → `PLACEMENT_TOP`；`2`/`"2"`/`"bottom"` → `PLACEMENT_BOTTOM`；其它 → 滚动 + `FieldLoss`，原值保留于 `5dm.extra` |
| 对象 `color` / `bcolor`、数组 `[2]` | 数值 `0..0xFFFFFF`、`#RRGGBB` → `0xFF000000 | rgb`；`#AARRGGBB` → full ARGB（alpha < 255 时同时写 `opacity` 百分比）；`rgb(r,g,b)` / `rgba(r,g,b,a)` → 不透明 ARGB；缺失/非法 → `0xFFFFFFFF` |
| 对象 `user` / `author`、数组 `[3]` | 非空且非 `"0"` → `Author.id{domain="5dm", id}`；否则匿名（无 author） |
| 对象 `text` / `content`、数组 `[4]` | `content.body.Text`；trim 后为空则跳过 + `FieldLoss`（保留非空占位文本原样） |
| 对象 `id` / `cid` | 非空时作为 `DanmakuRecord.id`、`source_danmaku` 与 `dan_any.platform_id` 扩展；否则由 `RecordIdProvider` 生成 |
| 对象 `dan_any`、数组 `[5]` | 内嵌载体：`"lossy"` → `LossyReimportRejected`；hex `DanmakuRecord` → 经 `content_digest` 复核无损还原；非字符串或损坏 → `MalformedInput` |
| 文件整体字节 | `DanmakuBundle.attachments` 的 BlobAttachment（EXACT_BYTE） |
| 条目序号 | `OriginLink` 的 `RecordLocator.Ordinal`（参与 `origin_id_v1`） |

不消费字段：字号、发送时间、weight（不发 `size_px`、`send_time`、`WeightSignal`，原记录 `size_px`/`send_time` 为 `None`）。无平台稳定 ID 的数组条目记录 id 由 `RecordIdProvider` 生成。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `5dm.extra` | `{"shape":"array"/"object","type":<原值>,"color":<原值>,"user":"..."}`：原始形态与字段原值（导出优先回放） |
| `dan_any.platform_id` | `data` 为对象 `id`/`cid` 的 UTF-8 字节（存在时） |

载荷 version 均为 `1U`，`5dm.extra` 的 `data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出形态：`{"dan_any":{client,impl,version,transformer,transformer_version,data},"code":0,"data":[[秒,type,color,user,text][,"dan_any"]]}`。
- type/color/user 优先回放 `5dm.extra` 原值（需与当前语义一致），否则输出规范值（type 0/1/2，color 为 `0xRRGGBB` 十进制，匿名 user 为 `0`）；秒值保留最短十进制原文。
- 原生 5dm 来源直接还原、不写第 6 段；升级产物且运行时有损写 `"lossy"`。
- 跨格式/无来源记录：`Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原）；`Lossy` 写 `"lossy"`（重导入抛 `AdapterError::LossyReimportRejected`）；`Pure` 省略根级 `dan_any` 与第 6 段。
- 格式边界：`size_px`/`send_time` 不进导出；原生数组形态不携带对象 `id`/`cid`；`Pure` 不携带任何 `dan_any` 载体。

## 配置

- 导入：`DanmakuAdapter::import_bytes_with_config` 接受 `dan_any.v3.AdapterImportOptions` 的 `media_id`，注入 `source_media`（`platform="5dm"`）。
- 导出：`DanmakuTransformer::export_bytes_with_config` 接受 `dan_any.v3.AdapterExportOptions` 的 `embed_mode`（`EMBED` / `LOSSY` / `NONE` 对应 `Embed` / `Lossy` / `Pure`）。
