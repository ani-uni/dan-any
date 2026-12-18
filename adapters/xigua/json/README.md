# xigua-json adapter

西瓜视频（ixigua.com）弹幕 JSON：`danmaku/list/v1` 的 `{start_time,end_time,count,data[],base_resp,default_input}`、`page_list/v1?format=json` 的 `{base_resp,data[],has_more,next_offset_time}`，以及自身跨格式导出产物 `{data[],dan_any}`（共三种 envelope）。v2 无 xigua（全历史零命中），无既有映射可继承。

## 元信息字段

| 字段 | 值 |
| --- | --- |
| `AdapterInfo.id` | `dan_any.adapter.xigua-json`（源码常量 `XIGUA_JSON_ID`） |
| `platform` | `xigua` |
| `carrier` | `json` |
| `format_version` | `None` |
| `source` | `None` |
| `format_string()` | `xigua.json` |

`detect()` 依据：根含 `base_resp` + `data` 时，有 `has_more`/`next_offset_time` 判为 Page，有 `start_time` + `end_time` 或都没有判为 List；或根含 `data` + `dan_any` 客户端标记（自身导出产物）判为 List。`data` 可为数组或 `null`（视作空窗口）。

## 源格式字段 → v3 映射

| 源字段 | 形态 | v3 目标 |
| --- | --- | --- |
| `danmaku_id` | 字符串 | `record.id` + `source_danmaku.id` + origin 材料；缺失时由 Provider 生成 |
| `text` | 正文字符串 | `content.body`（Text，不 trim）；空文本跳过 + FieldLoss |
| `offset_time` | 毫秒串 | `time.position_ms`；非法/越界置空 + FieldLoss |
| `text_color` | `0xRRGGBB` 串 | `font.color_argb`（补 FF alpha） |
| `gradient_colors` | 串数组 | 多色进标准 `TextGradient`（`gradient_even`）；首色与 `text_color` 同值不重复投影 |
| `user_info.user_id` | 字符串/数字 | `author.id`（domain=`xigua`） |
| `item_id` | 字符串 | `source_media.media_id`（可被注入值覆盖） |
| `position_type` | 数字 | 恒 `PLACEMENT_SCROLL_RTL`（Web 只读 top/bottom 字符串，线上 `position_type` 全 0） |
| 根 `start_time/end_time/count/base_resp/has_more/next_offset_time/default_input` | 元数据 | 无标准字段，进 `xigua.doc`（含原键序） |

不消费字段：`text_scale`（APK 无渲染消费点，不发 `size_px`）、`duration/score/digg_count/bury_count`（无官方权重公式，不发 WeightSignal）、`action_status/show_digg_num/digg_style/position_type`、`parent_danmaku_id`（Web 只作 UI 回复标记，不建 DanmakuRelation）、`skin_type/collision_type/move_type`、`avatarTag/couplet_info/danmakuType`（不进 `TAG_ADVANCED`）、`user_info` 其余字段；无发送绝对时间字段，`send_time` 不伪造。全部原值进扩展，不静默丢弃。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
| --- | --- | --- |
| `XIGUA_EXT_RAW` | `xigua.raw` | 整条 item（官方 26 键固定顺序 + 未知键字典序，排除 `dan_any`） |
| `XIGUA_EXT_SIGNALS` | `xigua.signals` | `digg_count/bury_count/score/action_status/text_scale/duration/show_digg_num/position_type/digg_style/danmakuType/source/parent_danmaku_id/skin_type/collision_type/move_type` |
| `XIGUA_EXT_AUTHOR` | `xigua.author` | `user_info` 其余字段（name/头像/粉丝/VIP 等，原样对象） |
| `XIGUA_EXT_DOC` | `xigua.doc` | 信封根字段（除 `data`/`dan_any`）与原始键序 |
| `XIGUA_EXT_SKIPPED` | `xigua.skipped` | 按 Ordinal 存的畸形/空文本条目（键为序位串），导出合并回放 |
| `@dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | `{"carrier":"dan_any"}`，标记语义来自内嵌载体 |

载体字段为 `dan_any`（`XIGUA_DAN_ANY_FIELD`），有损标记为 `"lossy"`（`XIGUA_LOSSY_FLAG`；PB 对应私有字段 1000/1001，见 `xigua/pb`）。

## 导出与有损标记

输出：按原 envelope 形态与官方键序重建的 JSON（List/Page/自身产物三选一），根级附结构化 `dan_any` 客户端信息；`page` 形态缺 `has_more` 时补 `false`。

- 原生路径（platform=`xigua`、format=`xigua.json`、无还原标记）：整条 `xigua.raw` 回放，`raw_replay_ok` 逐字段核对 `danmaku_id/text/offset_time/text_color/user_info.user_id`，编辑过的按语义覆盖；原生行不写 `dan_any`。
- 跨格式/无来源：按官方 26 键的核心子集重建，`dan_any=hex(DanmakuRecord)`，重导入经 `content_digest` 复核无损还原。
- 升级产物有损或 `ExportEmbedPolicy::Lossy`：写 `dan_any="lossy"`；重导入抛 `LossyReimportRejected`。
- 原始字节整块内嵌 BlobAttachment（`EXACT_BYTE`），记录级 `Ordinal` 定位；Ordinal 冲突条目追加尾部，不静默丢。
