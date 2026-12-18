# tencent-pb adapter

腾讯视频（qqlive）弹幕 protobuf：`/barrage/app/segment/{vid}/{segName}` 的 `DMSegment{comment_list:[DMComment]}`（30 秒/片），以及 `/barrage/app/base/{vid}` 的 `DMCommentListResponse` 分片索引形态（只含分片清单，不产出记录）。契约见 `proto/compat/tencent/videodanmaku/v1/videodanmaku.proto`（从官方 APK 生成代码重建，真样本解码→编码逐字节一致）。

## 元信息字段

| 字段 | 值 |
| --- | --- |
| `AdapterInfo.id` | `dan_any.adapter.tencent-pb`（源码常量 `TENCENT_PB_ID`） |
| `platform` | `tencent` |
| `carrier` | `pb` |
| `format_version` | `None` |
| `source` | `None` |
| `format_string()` | `tencent.pb` |

`detect()` 依据：能按 `DMSegment` 解码且首条 `DMComment.data_key`（字段 39）以 `id=` 开头（与 bili PB 同 wire 形状，故只认该强签名，不用 `ddw_comment_id` 兜底）；无弹幕时按 `DMCommentListResponse` 解码且 `segment_index` 非空。

## 源格式字段 → v3 映射

| PB tag / 字段 | v3 目标 |
| --- | --- |
| 1 `ddw_comment_id` (int64) | `record.id` + `source_danmaku.id` + origin 材料（全程 Int64，实测 > 2^53） |
| 3 `s_content` | `content.body`（Text）；空文本跳过 + FieldLoss |
| 8 `dw_time_point` (ms) | `time.position_ms`，整数直取；负数置空 + FieldLoss |
| 10 `ddw_post_time` (Unix 秒) | `send_time`；非正不置（不伪造导入时刻） |
| 40 `vuid` / 4 `ddw_uin` | `author.id`（vuid 优先，其次 uin，均缺则 `anonymous`）；两键独立保留 |
| 43 `track_type` | `placement`：0→SCROLL_RTL、1→TOP；其它→UNSPECIFIED + FieldLoss |
| 31 `str_color_info_json` | `font.color_argb`（取 `gradient_colors[0]`，`color` 仅兜底）；双色合法端点 → `TextGradient` |

不消费字段：2/5–7/9/11–30/32–39/41–42/44–56（昵称、头像、气泡、礼物、SKU、操作、版式、评分等）以及 1000/1001 私有段。标量进专用扩展；**嵌套 message / repeated message / map 一律以 protobuf 原始字节 hex 存进扩展**（见下表），不逐一建模，保证零信息损失、导出直接写回；整块原始字节另由附件兜底未知字段。不生成 WeightSignal（`show_weight/up_count/content_score/report_like_score` 无官方合成公式）。PB 是 JSON 载体的严格超集（JSON 把 `vuid` 抹空，且无 `colors/barrage_quality/dm_affix/action_info` 等）。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
| --- | --- | --- |
| `TENCENT_EXT_RAW` | `tencent.raw` | `target_id/uin`（Int64 以十进制串存）/is_friend/is_op/is_self/gift_url/rich_id_type/hot_type/user_vip_degree/data_key/hide_show_like_background/boost/block_quality_subtype |
| `TENCENT_EXT_AUTHOR` | `tencent.author` | `nick/head_url/qq_head_url/vuid` |
| `TENCENT_EXT_BUBBLE` | `tencent.bubble` | `id/level_pic/head_pic/back_pic/back_color` |
| `TENCENT_EXT_COLOR` | `tencent.color` | `content_style_raw`、`gradient`、`highlight_color`、`colors`（`DanmakuColors` 的 hex） |
| `TENCENT_EXT_SIGNALS` | `tencent.signals` | `show_weight/up_count/content_score/report_like_score/show_like_type` |
| `TENCENT_EXT_RENDER` | `tencent.render` | `track_type/priority/hold_time/content_type/first_tag`；`voice_data/image_data/video_data`（每个元素一个 hex） |
| `TENCENT_EXT_QUALITY` | `tencent.quality` | `hex`：`BarrageQuality` 原始字节 |
| `TENCENT_EXT_ACTION` / `PARENT` / `REPLY` / `GIFT` / `SHARE` / `FIRST_INFO` / `AFFIX` | `tencent.action` / `tencent.parent` / `tencent.reply` / `tencent.gift` / `tencent.share` / `tencent.first_info` / `tencent.affix` | `hex`：对应嵌套 message 原始字节 |
| `TENCENT_EXT_SKU` | `tencent.sku` | `items[]`：每个 `SkuItem` 的 hex |
| `TENCENT_EXT_OPERATION` | `tencent.operation` | `activity_type/dm_type/effect_id/data_hex`：`Any` 原始字节 |
| `TENCENT_EXT_EXTRA_DATA` | `tencent.extra_data` | `entries[]`：`key` + `type_url` + `value_hex`（map<int32, Any>） |
| `TENCENT_EXT_DOC` | `tencent.doc` | 分片索引元数据；`lead_dm_hex`、`emoji_animate_list`、`global_dm`（原始 message 字节 hex） |
| `@dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | `carrier=dan_any_ext`，标记语义来自内嵌载体 |

私有 PB 字段（远在官方最大号 56 之外，官方客户端按 proto3 未知字段忽略）：

| 字段号 | 名称 | 含义 |
| --- | --- | --- |
| 1000 | `dan_any_ext` | 每条 DMComment 的反向载体：`hex(DanmakuRecord)`（digest 复核无损还原）或 `"lossy"`（重导入抛 `LossyReimportRejected`） |
| 1001 | `dan_any_client` | 产物客户端信息（结构化 ClientInfo 的 JSON 串），只写首条 |

## 导出与有损标记

输出：`DMSegment{comment_list:[DMComment]}`（与 `/barrage/app/segment/` 同构），字段用标准语义覆盖编辑过的标量，嵌套 message 从扩展 hex 解开后原样写回。

- 原生路径（platform=`tencent`、format=`tencent.pb`、无还原标记）：不写私有载体；升级产物有损时强制 `dan_any_ext="lossy"`。
- 跨格式/无来源：`TencentPbTransformer` 默认 `Embed`（`dan_any_ext=hex(DanmakuRecord)`，重导入无损还原）；`Lossy` 模式写 `"lossy"`。
- `dan_any_ext="lossy"` 重导入抛 `LossyReimportRejected`；损坏载体抛 `MalformedInput`。
- 时间缺失用 `dw_time_point=-1` 哨兵（proto3 标量无 absent；导入侧判负数非法置空，不伪造 0）；`position_ms > 2147483647` 抛 `UnsupportedFeature`（int32 承载不了）。
- 原始字节整块内嵌 BlobAttachment（`EXACT_BYTE`），记录级 `Ordinal` 定位；gzip 解压不在适配器内。
