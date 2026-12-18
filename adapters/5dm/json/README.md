# 5dm-json adapter

源格式：5dm 弹幕 JSON（官方接口 `wp-json/moe/v1/danmaku/<dv>?line=<线路>&episode=<集号>`），根对象为 `{"code":0,"records":[{"id":..,"time":..,"text":".."}],"data":[[time,type,color,author,text],...]}`；`records[i]` 与 `data[i]` 按序号一一对应，`records[i].id` 是该条官方弹幕 ID。也兼容 data-only / records-only 与对象条目形态（`code` 为 `0` / `"0"` 或缺省）。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.5dm-json` |
| platform | `5dm` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `5dm.json` |

`detect()` 依据：JSON 根为对象、无 `comments` 键、`code` 为 `0` / `"0"` 或缺省，且满足以下任一条件：`records` 为数组（官方响应总是携带）；`data` 为非空数组且至少一个对象条目同时含 `time`/`progress` 与 `text`/`content`；`data` 为非空数组且至少一个至少 5 段数组条目的 type 为 `right`/`scroll`/`top`/`bottom` 字符串或 color 为 `#`/`rgb`/`rgba` 开头字符串。纯数值五元组 data-only 不命中（避免误占 dplayer-json；官方响应有 `records` 仍命中）。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| 根 `code` | 闸门：非 `0` / `"0"` → `MalformedInput` |
| 官方 `records[i]` + `data[i]` | `records` 与 `data` 按序号配对：`records[i].id` 作为该条官方弹幕 ID（`data` 五元组本身不带 id）；`records[i].time/text` 与 `data[i][0]/[4]` 同值。同时存在时校验二者等长、records 为对象、id 为字符串/数字或显式 `null`（`null` 表示无官方 ID）；对可解析的 data 条目按十进制精确值逐条校验 time/text 对齐（非四舍五入毫秒），不一致或对象自带 id 与 records.id 冲突报 `MalformedInput`；data 条目本身形态/字段非法（如负时间、非字符串文本）或 data 不可解析时交给条级 `FieldLoss` 跳过，不视为对齐冲突（records 形态/id 校验仍先执行） |
| 数组 `[time, type, color, user, text]` | 各字段映射如下；第 6 段为内嵌载体；官方 `data` 形态的 `id` 来自同序号 `records[i].id` |
| 对象 `time` / `progress` | `time.position_ms`（十进制秒精确解析，非法/负值/越界跳过 + `FieldLoss`） |
| 对象 `type` / `position`、数组 `[1]` | `0`/`"0"`/`"right"`/`"scroll"` → `PLACEMENT_SCROLL_RTL`；`1`/`"1"`/`"top"` → `PLACEMENT_TOP`；`2`/`"2"`/`"bottom"` → `PLACEMENT_BOTTOM`（官方发送 UI 仅提供 0 滚动 / 1 顶部，2 作为兼容读取）；其它 → 滚动 + `FieldLoss`，原值保留于 `5dm.extra` |
| 对象 `color` / `bcolor`、数组 `[2]` | 数值 `0..0xFFFFFF`、`#RRGGBB` → `0xFF000000 | rgb`；`#AARRGGBB` → full ARGB（alpha < 255 时同时写 `opacity` 百分比）；`rgb(r,g,b)` / `rgba(r,g,b,a)` → 不透明 ARGB；缺失/非法 → `0xFFFFFFFF` |
| 对象 `user` / `author`、数组 `[3]` | 非空且非 `"0"` → `Author.id{domain="5dm", id}`；否则匿名（无 author） |
| 对象 `text` / `content`、数组 `[4]` | `content.body.Text`；trim 后为空则跳过 + `FieldLoss`（保留非空占位文本原样） |
| 弹幕 ID（`records[i].id` 或对象 `id`/`cid`） | 适配器内不做重复 ID 去重：重复记录 id 按原样保留（由显式 `@processing.import_dedupe` 折叠）。非空时作为 `DanmakuRecord.id`、`source_danmaku`、`origin_id_v1` 的 `danmaku_id` 与 `dan_any.platform_id` 扩展；否则由 `RecordIdProvider` 生成，origin 材料退化用语义内容摘要 + 同摘要出现次序（`digest:<hex>:<occ>`，不受跳过条目前置影响）。`records` 与 `data` 配对时 `records[i]` 仅支持 `id`（不回退 `cid`）：字符串/数字为非空 ID，显式 `null`/空串表示无官方 ID；缺键或类型非法报 `MalformedInput`；records-only 模式下 `records` 数组按普通对象条目解析，仍兼容 `cid`。`records`/`data` 非数组（非 null）、同时存在时长度/条目/字段不一致、对象 data 自带 id 与 records.id 冲突均报 `MalformedInput` |
| 对象 `dan_any`、数组 `[5]` | 内嵌载体：`"lossy"` → `LossyReimportRejected`；hex `DanmakuRecord` → 经 `content_digest` 复核无损还原；非字符串或损坏 → `MalformedInput` |
| 文件整体字节 | `DanmakuBundle.attachments` 的 BlobAttachment（EXACT_BYTE） |
| 条目序号 | `OriginLink` 的 `RecordLocator.Ordinal` 为输入数组下标；无官方 ID 时 `origin_id_v1` 的退化材料用语义内容摘要 + 出现次序（`digest:<hex>:<occ>`），导出往返稳定 |

不消费字段：字号、发送时间、weight（不发 `size_px`、`send_time`、`WeightSignal`，原记录 `size_px`/`send_time` 为 `None`）。无平台稳定 ID 的条目（无对应 `records[i].id` 且对象无 `id`/`cid`）记录 id 由 `RecordIdProvider` 生成。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `5dm.extra` | `{"shape":"array"/"object","type":<原值>,"color":<原值>,"user":"..."}`：原始形态与字段原值（导出优先回放） |
| `dan_any.restored_carrier` | 标准恢复载体标记（唯一判定依据，不依赖 fidelity note）：该来源由内嵌 `dan_any` 恢复（`@dan_any.build_restored_origin` 构造：`source_danmaku=None`、`source_author=None`、无 `dan_any.platform_id`、`origin_id` 使用 `restored:<record.id>`）；导入时忽略外层 `id`/user；二次导出按统一 `resolve_carrier_action` 写内嵌载体（默认 Embed 写第 6 段 hex、Lossy 写 `"lossy"`、Pure 省略） |
| `dan_any.platform_id` | `data` 为官方弹幕 ID（`records[i].id` 或对象 `id`/`cid`）的 UTF-8 字节（存在时） |

载荷 version 均为 `1U`，`5dm.extra` 的 `data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出形态：`{"dan_any":{client,impl,version,transformer,transformer_version,data},"code":0,"records":[{"id":..,"time":..,"text":".."}],"data":[[秒,type,color,user,text][,"dan_any"]]}`；`records` 与 `data` 同序一一对应，`id` 仅取原生 5dm 来源的 `source_danmaku.id`（无官方 ID 或跨格式记录写 `null`；仅规范非负十进制整数、无前导零且不超过 15 位时输出 JSON 数字，其它一律输出字符串，保证合法 JSON 与重导入一致）。
- type/color/user 优先回放 `5dm.extra` 原值（需与当前记录语义一致，否则输出规范值：type 0/1/2、color `0xRRGGBB` 十进制、user 取当前 author 或匿名 `0`；记录无 author 时输出规范 `0`，但原生 `extra.user == ""` 时回放空串 `""`）；秒值保留最短十进制原文。
- 每条记录的来源按 Native > Restored > Foreign 选择（`@dan_any.select_primary_origins`），与 origin 挂载顺序无关；原生 5dm 来源直接还原、不写第 6 段；升级产物且运行时有损写 `"lossy"`；`records` 始终按官方形态输出。由内嵌 `dan_any` 恢复的记录（带标准 `dan_any.restored_carrier` 标记）默认 Embed 模式二次导出继续写第 6 段载体、`records.id` 写 `null`（Lossy 写 `"lossy"`，Pure 省略载体）。
- 跨格式/无来源记录：`Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原）；`Lossy` 写 `"lossy"`（重导入抛 `AdapterError::LossyReimportRejected`）；`Pure` 省略根级 `dan_any` 与第 6 段。
- 格式边界：`size_px`/`send_time` 不进导出；官方数组形态的 ID 通过并行 `records` 数组承载；`Pure` 不携带任何 `dan_any` 载体。

## 配置

- 导入：`DanmakuAdapter::import_bytes_with_config` 接受 `dan_any.v3.AdapterImportOptions` 的 `media_id`，注入 `source_media`（`platform="5dm"`）。
- 导出：`DanmakuTransformer::export_bytes_with_config` 接受 `dan_any.v3.AdapterExportOptions` 的 `embed_mode`（`EMBED` / `LOSSY` / `NONE` 对应 `Embed` / `Lossy` / `Pure`）。
