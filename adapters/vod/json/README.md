# vod-json adapter

通用 `vod.json` 交换格式（**不是视频平台**，v2/DanUni 的交换载体；以 dmku / yzmplayer 原生口径为准）：`{code,name,danum,danmuku:[[秒,mode,颜色,cid,文本,ip,日期,字号px,user,...]]}`。

## 元信息字段

| 字段 | 值 |
| --- | --- |
| `AdapterInfo.id` | `dan_any.adapter.vod-json`（源码常量 `VOD_JSON_ID`） |
| `platform` | `vod` |
| `carrier` | `json` |
| `format_version` | `None` |
| `source` | `None` |
| `format_string()` | `vod.json` |

`detect()` 依据：根为 JSON 对象且同时含 `danmuku`（数组）与 `danum` 键（要求 `danum` 是避免误吞 artplayer 的 `danmuku` 键；v2 的严格 Zod 检测会漏掉真实 dmku 的 `rgb()` / 小数 px 数据）。

## 源格式字段 → v3 映射

| 源字段 | 形态 | v3 目标 |
| --- | --- | --- |
| 行[0] | 秒（十进制） | `time.position_ms`（精确到最近毫秒，半值远离零）；非法置空 + FieldLoss |
| 行[1] | `right`/`top`/`bottom` | `appearance.placement`；未知回退 `SCROLL_RTL` + FieldLoss（不采纳 dmku 的整条丢弃） |
| 行[2] | `#RRGGBB`/`#RGB`/`rgb()`/裸 hex | `font.color_argb`（RGB888 补 FF alpha）；非法置空 + FieldLoss |
| 行[3] | cid（dmku 的弹幕 id，**非发送者**） | `source_danmaku`（domain=`vod`）；空 cid 时 `origin_id_v1` 的 `danmaku_id` 用 `@identity.DigestOriginTracker` 的 `digest:<sha256>:<occ>` |
| 行[4] | 文本 | `content.body`（Text）；空文本跳过 + FieldLoss |
| 行[5] ip / 行[6] 日期 | 展示串 `m-d H:i` | —（不冒充 `send_time`） |
| 行[7] | 字号 px（可小数） | `font.size_px`（四舍五入整数，原值保留 + FieldLoss） |
| 行[8] user | 字符串 | — |
| 根 `code/name/danum` | 元数据 | —（进 `vod.doc`；code 0/23/缺失均接受，只记 note） |
| `danum` 之前的两条行 | dmku 系统提示 | —（跳过，进 `vod.skipped` 供导出恢复；`danum=0` 时全跳过） |

不消费字段：ip、日期、user、多余段，以及 `send_time/weight/opacity/bold`（格式没有对应语义，不伪造）。整行原样进 `vod.raw`。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
| --- | --- | --- |
| `VOD_EXT_RAW` | `vod.raw` | 整行 JSON 数组原文（含 `rgb()` 原串、小数 px、user、多余段） |
| `VOD_EXT_DOC` | `vod.doc` | `code/name/danum` |
| `VOD_EXT_SKIPPED` | `vod.skipped` | `danum` 之前的系统提示行原文数组；导出时先回放 |
| `VOD_UPGRADE_TIP_TYPE` | 升级提示类型 | v1/v2 `danuni` tip（`meassage/version/data`），用于有损升级判定 |
| 标准扩展 `dan_any.restored_carrier` | — | `OriginRecord` 由内嵌载体无损还原的标记（无 `source_danmaku`/`source_author`/`dan_any.platform_id`；`origin_id` 的 `danmaku_id` 固定 `restored:<record.id>`） |
| `VOD_DAN_ANY_INDEX` | `9` | 内嵌载体段位（行[9]，第 10 段；dmku 只读 [0..7]，v2 `rest(any)` 接受） |

内嵌字段值写在行[9]：`hex(DanmakuRecord)` 或 `"lossy"`（`VOD_LOSSY_FLAG`）。

## 导出与有损标记

输出：`{"dan_any":{...},"code":23,"name":"<media_id>","danum":N,"danmuku":[[...]]}`（严格输出：code=23、6 位大写 `#RRGGBB`、整数 px、恒 9 段；`danum` 只数真实记录，不含系统提示）。

- 导出策略统一为 `@adapter_api.ExportEmbedPolicy`（`Embed`/`Lossy`/`Pure`）：按 `Native > Restored > Foreign` 优先级选主来源（`@dan_any.select_primary_origins`），再由 `@dan_any.resolve_carrier_action` 决定第 10 段内嵌载体。
- 原生路径（platform=`vod`、format=`vod.json` 且非 Restored）：取标准语义覆盖时间/模式/颜色/字号/正文，ip/日期/user 等未知段回放 `vod.raw`；`time`/`color` 语义缺失时回放原始段（不伪造 `0`/`#FFFFFF`）；Native 不写内嵌（升级产物且运行时检出有损写 `"lossy"`）。
- Restored/Foreign 或无来源：`Embed` 第 10 段写 `hex(DanmakuRecord)`（重导入无损还原），`Lossy` 写 `"lossy"`，`Pure` 省略。Restored 来源在 Embed 模式再次导出时继续内嵌载体，不降级为 Native。
- 恢复还原（`dan_any.restored_carrier`）：内嵌记录为权威（id/语义/digest 全取内嵌值），不写 `source_danmaku`/`source_author`/`dan_any.platform_id`；`origin_id = origin_id_v1(..., danmaku_id="restored:<record.id>", author_id="anonymous")`。
- 重导入遇到 `"lossy"` 抛 `LossyReimportRejected`，损坏载体抛 `MalformedInput`。
- 原始字节整块内嵌 BlobAttachment（`EXACT_BYTE`），记录级 `Ordinal` 定位；文档级 `vod.doc`/`vod.skipped` 挂在主来源 origin，全跳过时补 synthetic origin 承载（避免系统提示丢失）。
