# aiyifan-json adapter

爱壹帆 / 酷播（iyf.tv / kubb.tv）弹幕 JSON，接受 Web 通道（`data.info`）、App 通道（`data.list`）两种 envelope 及裸数组，item 结构同构。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.aiyifan-json` |
| platform | `aiyifan` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `aiyifan.json` |

 Transformer：`dan_any.transformer.aiyifan-json`（`format_string()` 同为 `aiyifan.json`）。

detect 命中依据：根数组、Web 的 `data.info` 或 App 的 `data.list` 中，扫描到任一对象元素同时含 `guid` 与 `contxt`（刻意不把 `second`/`position`/`uid` 纳入签名，避免畸形值毁整份文件或无法识别自身导出产物）。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `guid` | `source_danmaku.id`；空/缺失时记录 ID 由 Provider 生成，不设置 `source_danmaku` / `dan_any.platform_id`，`origin_id_v1` 使用内容摘要退化材料，导出写空 `guid`（不回退为合成记录 ID） |
| `second`（秒，Web 浮点 / App 整型） | `time.position_ms = round(second × 1000)`；非法置空并记 FieldLoss |
| `position` 0/1/2 | `appearance.placement` = SCROLL_RTL / TOP / BOTTOM；非法按滚动 |
| `color`（`#rrggbb` / `#aarrggbb`） | `appearance.font.color_argb`（8 位保留 alpha；6 位补 FF）；空串/畸形不置 |
| `contxt` | `content.body = Text`（纯文本，原样保留） |
| `uid`（数字/数字串） | `author.id{domain="aiyifan", id}`；0/缺失 → `anonymous` |
| `lid`_`vid`（uniqueKey） | `source_media.media_id` = `{lid}_{vid}`；无则退回适配器 `media_id` |

明确不映射到标准语义的字段：`addTime`（发布者本地墙钟 + 伪造 Z，绝对时刻不可恢复 → 不置 `send_time`，原串进 `aiyifan.time` 并记 FieldLoss）、`font`（恒空，字号由客户端本地档位决定 → 不进 `FontStyle.size_px`）、无透明度字段（不发 `opacity`）、`good`/`gid`（点赞计数/会员徽章，无合成公式 → 不发 WeightSignal）、`nickName`/`avatar`/`country`/`userKey`/`prefix`（作者展示样式）、`lid`/`vid`/`cid`/`id`（媒体身份副本）、`type`/`level`/`bigV`/`isOfficalUP`/`processContext`/`isDeleted`/`reportCount`/`isLike` 等（兜底进 `aiyifan.raw`）。

## 扩展载荷字段

| payload_type | 内部键与含义 |
|---|---|
| `aiyifan.raw` | 未建模/非法顶层键（`second`/`position` 非法值、`addTime` 非串、`uid` 形态不符、其余未知键） |
| `aiyifan.signals` | `good`（点赞数）、`gid`（会员徽章） |
| `aiyifan.author` | `nickName` / `avatar` / `country` / `userKey` / `prefix` |
| `aiyifan.style` | `color_raw`（颜色原串，含空串与大小写/6-8 位形态）、`font_raw`（键名写出为 `font`） |
| `aiyifan.media` | `lid` / `vid` / `cid` / `id` |
| `aiyifan.time` | `addTime` 原串（不参与任何时间计算） |
| `aiyifan.doc` | envelope 级 `ret` / `msg` / `data_code` / `data_msg`（前缀避免同名覆盖） |
| `dan_any.restored_carrier` | `carrier`：标记标准语义来自 `dan_any` 内嵌载体 |

## 导出与有损标记

Transformer 输出 Web 通道形态：`{"ret":200,"data":{"code":0,"msg":null,"info":[...]},"msg":null,"dan_any":{客户端信息}}`。每条 item 按官方字段序写出，`second` = `position_ms/1000`（浮点），`position` 按 TOP=1/BOTTOM=2/其余=0，颜色优先回放 `color_raw`，`addTime` 仅回放原串；`size_px`/`opacity`/`bold` 不进产物，SCROLL_LTR 折叠为 0，`send_time` 不写 `addTime`。

`dan_any` 字段（复用了 `@dan_any.DAN_ANY_KEY` = `dan_any`）：原生 aiyifan 来源直接还原、不写载体；跨格式来源或无来源时默认 Embed 写 `dan_any=hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原），Lossy 模式写 `dan_any="lossy"`；v1/v2 升级产物且运行时检出有损强制写 `"lossy"`。重导入遇到 `dan_any="lossy"` 抛 `AdapterError::LossyReimportRejected`。文件级原始字节整块进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal 定位。

另：源码中另有 `dan_any.upgrade.tip` 扩展（core 唯一归属），用于 v1/v2 升级产物的有损判定。
