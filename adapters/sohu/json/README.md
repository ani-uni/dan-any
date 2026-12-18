# sohu-json adapter

搜狐视频（tv.sohu.com）弹幕 JSON：`dmh5/dmListAll` 完整响应（`{msg,ver,status,info:{...,comments}}`）或调用方剥出的 info-only 对象。

## 元信息字段

| 字段 | 值 |
| --- | --- |
| `AdapterInfo.id` | `dan_any.adapter.sohu-json`（源码常量 `SOHU_JSON_ID`） |
| `platform` | `sohu` |
| `carrier` | `json` |
| `format_version` | `None` |
| `source` | `None` |
| `format_string()` | `sohu.json` |

`detect()` 依据：根对象含 `info` 对象且 `info.dfopt` 带 `c/s/m/p/l` 任一默认键，或 `comments`/`recommend_comments` 数组里能认出 `c` 字符串 + `v` 数字 + `i`（字符串/数字）+ 至少一个伴随键（`uid/t/created/dd`）的条目；info-only 时同一判据直接作用于根对象。

## 源格式字段 → v3 映射

| 源字段 | 形态 | v3 目标 |
| --- | --- | --- |
| `c` | 正文字符串 | `content.body`（Text）；空文本跳过 + FieldLoss |
| `v` | 整数秒 | `time.position_ms = v*1000` |
| `i` | 19 位字符串（数字亦接受） | `record.id` + `source_danmaku.id` + origin 材料 |
| `uid` | 字符串 | `author.id`（domain=`sohu`；空串 → 无作者） |
| `created` | Unix 秒 + 3 位小数字符串 | `send_time` |
| `dd` | 同值 number | `created` 缺失时的 `send_time` 兜底 |
| `t`（`"df"`/对象/JSON 字符串对象）与 `info.dfopt.c` | 颜色 | `appearance.font.color_argb`（按官方规则取 `t.c`，否则回退 `dfopt.c`） |
| — | 位置 | 恒 `PLACEMENT_SCROLL_RTL`；`size_px`/`opacity` 不置 |

不消费字段：`t.p/t.m/t.s/t.l`（官方 Web/App 均不读，`p="t"` 是发送默认值而非顶部）、`t.vip`、`name/photo`、`fcount/star/userVip/roleType/roleId/type`、`recommend_comments`（不作为记录导入）、`info` 与根级其它字段、`dan_any` 载体键。以上原值均进扩展，不静默丢弃。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
| --- | --- | --- |
| `SOHU_EXT_RAW` | `sohu.raw` | 整条原始 item（15 键 + 未知键，逐字回放；排除 `dan_any`），含 `t`/`created`/`dd` 原值 |
| `SOHU_EXT_STYLE` | `sohu.style` | `form`（df/object/json_string/missing/invalid）、`c/s/m/p/l/vip`（`t` 的命名镜像） |
| `SOHU_EXT_SIGNALS` | `sohu.signals` | `fcount/star/userVip/roleType/roleId/type` 原值；官方无权重公式，不生成 WeightSignal |
| `SOHU_EXT_AUTHOR` | `sohu.author` | `name/photo`（字符串原值） |
| `SOHU_EXT_DOC` | `sohu.doc` | `envelope`、`root_extra`、`info_extra`、`root_order`、`info_order`（含 `dfopt`、`recommend_comments`） |
| `SOHU_EXT_SKIPPED` | `sohu.skipped` | `items[]`：`index` 原始序位 + `item` 原始 JSON（空文本/畸形条目） |
| `@dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | `carrier=dan_any`，标记语义来自内嵌载体 |

## 导出与有损标记

输出：按原始键序重建的响应 JSON（默认完整响应；doc 记为 info-only 时只输出 `info` 对象），条目保持官方键序。载体字段为 `dan_any`（`SOHU_DAN_ANY_FIELD`）。

- 原生路径（platform=`sohu`、format=`sohu.json`、无还原标记）：以 `sohu.raw` 为底回放，仅覆盖正文 `c` 与记录确有标准值的 `v/i/uid`；`t/created/dd` 缺失不伪造键。
- 跨格式/无来源：按官方 15 键重建，`dan_any` 写 `hex(DanmakuRecord)`，重导入经 `content_digest` 复核无损还原。
- 升级产物有损或 `@adapter_api.ExportEmbedPolicy::Lossy`：写 `dan_any="lossy"`；重导入抛 `LossyReimportRejected`。
- 原始字节整块内嵌 BlobAttachment（`EXACT_BYTE`），记录级 `Ordinal` 定位；`sohu.skipped` 按原序位合并回放，Ordinal 冲突追加尾部不静默丢。
