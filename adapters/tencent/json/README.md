# tencent-json adapter

腾讯视频（qqlive）弹幕 JSON：`/barrage/segment/{vid}/{segName}` 的 `{"barrage_list":[...]}`，以及 `/barrage/base/{vid}` 的分片索引形态（只含 `segment_index` 等元数据，不产出记录）。

## 元信息字段

| 字段 | 值 |
| --- | --- |
| `AdapterInfo.id` | `dan_any.adapter.tencent-json`（源码常量 `TENCENT_JSON_ID`） |
| `platform` | `tencent` |
| `carrier` | `json` |
| `format_version` | `None` |
| `source` | `None` |
| `format_string()` | `tencent.json` |

`detect()` 依据：字节含 `"barrage_list"` 或 `"segment_index"`；解析后根级 `barrage_list` 是数组，或有对象 `segment_index` + `segment_span` 且无 `barrage_list`（`barrage_list` 是腾讯独有键名，不与其它平台 JSON 互判）。

## 源格式字段 → v3 映射

| 源字段 | 形态 | v3 目标 |
| --- | --- | --- |
| `content` | 正文字符串 | `content.body`（Text）；空文本跳过 + FieldLoss |
| `id` | 字符串十进制 Int64（实测 > 2^53） | `record.id` + `source_danmaku.id` + origin 材料 |
| `time_offset` | 毫秒（字符串/数字） | `time.position_ms`，整数直取；缺失/非法置空 + FieldLoss |
| `create_time` | Unix 秒字符串 | `send_time`；非正/缺失不置（不伪造导入时刻） |
| `vuid` / `uin` | 字符串 / 数字 | `author.id`（vuid 优先，其次 uin，均缺则 `anonymous`） |
| `track_type` | 数字 0/1 | `placement`：0→SCROLL_RTL、1→TOP（顶层弹幕，非竖排）；其它→UNSPECIFIED + FieldLoss |
| `content_style`（串中 JSON） | `gradient_colors[0]` 优先、`color` 兜底 | `font.color_argb`；双色合法端点 → `TextGradient` |

不消费字段：`show_weight/up_count/content_score/report_like_score/show_like_type`（四个独立信号，无官方合成公式，不生成 WeightSignal）、`is_op/head_url/nick/bubble_*/rich_id_type/user_vip_degree/hot_type/gift_info/share_item/relate_sku_info/block_quality_subtype/data_key` 等。全部进扩展载荷，不静默丢弃；JSON 载体的 `vuid` 恒空串，升级为 PB 时会缺 vuid（载体固有限制）。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
| --- | --- | --- |
| `TENCENT_EXT_RAW` | `tencent.raw` | 未被专用载荷承接的原始标量（如 `is_op`、`data_key`、`hot_type`、`block_quality_subtype` 等）；畸形值也回落此处 |
| `TENCENT_EXT_AUTHOR` | `tencent.author` | `nick/head_url/qq_head_url/vuid/uin` |
| `TENCENT_EXT_BUBBLE` | `tencent.bubble` | `id/level_pic/head_pic/back_pic/back_color` |
| `TENCENT_EXT_COLOR` | `tencent.color` | `primary/gradient/position/is_gradient`、extras、`highlight_color`、`content_style_raw`（原始串始终保留） |
| `TENCENT_EXT_SIGNALS` | `tencent.signals` | `show_weight/up_count/content_score/report_like_score/show_like_type` |
| `TENCENT_EXT_RENDER` | `tencent.render` | `track_type/priority/hold_time/content_type/first_tag` |
| `TENCENT_EXT_GIFT/SHARE/SKU` | `tencent.gift` / `tencent.share` / `tencent.sku` | `gift_info`/`share_item`/`relate_sku_info` 子树原样 |
| `TENCENT_EXT_DOC` | `tencent.doc` | 分片索引元数据（`total/count_to_display/segment_span/...`；或根级 `danuni` tip 另存升级提示类型） |
| `@dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | `carrier=dan_any`，标记语义来自内嵌载体 |

## 导出与有损标记

输出：与官方 `/barrage/segment/` 同构的 `{"barrage_list":[...],"dan_any":{...}}`，字段顺序照线上实测，根级 `dan_any` 为结构化产物客户端信息。载体字段为 `dan_any`（`TENCENT_DAN_ANY_FIELD`）。

- 原生路径（platform=`tencent`、format=`tencent.json`、无还原标记）：优先回放 `tencent.*` 扩展原值，再以标准语义覆盖 `content/time_offset/track_type` 等编辑；`time_offset` 缺失时不写该键（不伪造 0），`create_time` 有 `send_time` 才写。
- 跨格式/无来源：`TencentJsonTransformer` 默认 `Embed`，`dan_any=hex(DanmakuRecord)` 重导入无损还原；`Lossy` 模式写 `"lossy"`。
- v1/v2 升级产物 + 运行时检出有损 → 强制写 `dan_any="lossy"`，重导入抛 `LossyReimportRejected`。
- `tencent.render.track_type` 优先回放，竖排/未知值无法从 Placement 恢复时靠它保真。
- 原始字节整块内嵌 BlobAttachment（`EXACT_BYTE`），记录级 `Ordinal` 定位；分片索引形态只产出 origin（无记录），元数据进 `tencent.doc`。
