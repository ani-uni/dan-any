# xigua-pb adapter

西瓜视频（xigua / ixigua.com）protobuf 弹幕适配器：输入 `/vapp/danmaku/page_list/v1/?format=proto` 返回的 `application/x-protobuf` 原始响应字节（`DanmakuPageListResponse` 分页信封，50 条/页、毫秒游标）。协议由官方 APK 9.8.2 生成类的 `writeTo()` 逆向得到（APK 与 GitHub 均无原始 `.proto`），字段号经线上 PB 样本核对；私有扩展只用 1000/1001 段。

## 元信息字段

| 字段 | 值 |
|---|---|
| `id` | `dan_any.adapter.xigua-pb`（转换器：`dan_any.transformer.xigua-pb`） |
| `version` | `0.1.0` |
| `platform` | `xigua` |
| `carrier` | `pb` |
| `format_version` | `None` |
| `source` | `None` |

detect 依据：顶层同时有字段 1（wire 2，repeated Danmaku）与字段 101（wire 2，base_resp），且首条 Danmaku 内含字段 1/2/3（danmaku_id/item_id/text）；据此区别于 `GetDanmakuResponse`（data 在字段 4）和其它平台的 PB。

## 源格式字段 → v3 映射

| 源字段（Danmaku tag） | v3 目标 | 说明 |
|---|---|---|
| 1 `danmaku_id` | `DanmakuRecord.id`、`OriginRecord.source_danmaku.id` | 稳定源 ID，同时参与 `origin_id_v1` |
| 3 `text` | `data.content.body.Text` | 原文；空/纯空白跳过并记 FieldLoss |
| 4 `offset_time` | `data.time.position_ms` | 毫秒，uint32 范围内直取；越界则 time 置空并记 FieldLoss |
| 10 `text_color` | `data.appearance.font.color_argb` | `0xRRGGBB` 字符串补 FF alpha；非法则颜色置空并记 FieldLoss |
| 20 `gradient_colors` | `font.gradient` | 多色等距生成 stop，非法色忽略 |
| 8 `user_info.user_id` | `data.author.id{domain="xigua"}` | 空/`0` 不产生 author |
| 无位置字段 | `data.appearance.placement = PLACEMENT_SCROLL_RTL` | 官方 Web 恒滚动；`position_type` 不参与映射 |
| 2 `item_id` | `OriginRecord.source_media.media_id` | 适配器配置 `media_id` 优先 |
| 无发送时间字段 | `data.send_time = None` | 响应无绝对发送时间，不伪造 |

不消费为标准语义的字段：5 `digg_count`、6 `bury_count`、7 `device_id`、9 `action_status`、11 `text_scale`（float 但官方渲染层无消费点）、12 `duration`、13 `show_digg_num`、14 `score`、15 `position_type`、16 `discipulus`、17 `digg_style`、18 `avatarTag`、19 `danmakuType`、21 `source`、22 `couplet_info`、23 `parent_danmaku_id`、`user_info` 其余字段，以及信封字段 2 `has_more`、3 `next_offset_time`、101 `base_resp`。它们不生成 `size_px` / `opacity` / `WeightSignal` / `DanmakuRelation` / `TAG_ADVANCED`；原值保留在扩展中。

## 扩展载荷字段

| `payload_type` | 内容 | 写入时机 |
|---|---|---|
| `xigua.raw` | 整条 PB message 的字段号→wire→值串（含未知字段的十六进制原值） | 每条记录 |
| `xigua.doc` | 信封元数据 `next_offset_time`、`has_more` | 原生导入 |
| `dan_any.restored_carrier` | 标记标准语义来自私有字段 1000 内嵌载体 | 内嵌还原路径 |

`adapters/xigua/common` 还声明 `xigua.signals` / `xigua.author` / `xigua.skipped`，本适配器不写出这些载荷。

## 导出与有损标记

- 原生来源（platform=`xigua`、format=`xigua.pb`、带 `xigua.raw` 且非还原标记）：按标准字段重建 `Danmaku` 原值回放；未知字段按 proto3 规则重新序列化时省略，原始字节仍在 `DanmakuBundle.attachments`。
- 跨格式、无来源或内嵌还原记录：字段 1000 `dan_any` 写 `hex(DanmakuRecord)`，重导入无损还原。
- `ExportEmbedPolicy::Lossy`（或升级有损标记）：字段 1001 `dan_any_lossy` 写 `lossy`，重导入以 `LossyReimportRejected` 拒绝。
- `base_resp.status_code != 0`、解码失败或空信封以 `MalformedInput` 拒绝；空文本/越界时间等记 FieldLoss，语义保真相应降为 `PARTIAL`，整批字节仍为 `EXACT_BYTE`。
