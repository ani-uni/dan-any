# hanjutv-json adapter

源格式：韩剧TV / 韩小圈（hanjutv）弹幕 JSON，item 为 `{did,t,con,fs,sc,ec,tp[,lc,bc,qua]}`；支持根级 `danmus`、`data.danmus` 包裹和裸数组三种 envelope。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.hanjutv-json` |
| platform | `hanjutv` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `hanjutv.json` |

`detect()` 依据：envelope 中目标数组存在；根级/包裹层出现 `danmus` 数组即接受，裸数组要求元素同时含 `did`、`con`、`t`、`tp`、`sc` 五键（该组合为平台独有）。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `did`（官方稳定 ID） | `DanmakuRecord.id`；`source_danmaku.id`；`origin_id_v1` 材料 |
| `t` | `time.position_ms`（已是毫秒，整数直取；越界置空 + `FieldLoss`） |
| `con` | `content.body.Text`；空/纯空白跳过 + `FieldLoss` |
| `tp` 1 / 2 | `PLACEMENT_SCROLL_RTL` / `PLACEMENT_TOP`；原值进 `hanjutv.origin_mode` |
| `tp` 其它 | 按滚动处理 + `FieldLoss`；原值保留 |
| `sc`（起始色，24 位 RGB） | `appearance.font.color_argb = 0xFF000000|sc`；合法原值进 `hanjutv.style` |
| `sc≠ec` 且双色合法 | `TextGradient` 两色渐变（标准语义）；`ec` 原值进 `hanjutv.style` |
| `fs`（恒 5，非像素字号） | 不发 `size_px`；原值进 `hanjutv.style` |
| `lc`（点赞计数）、`bc`（语义未知）、`qua`（lc 派生档位） | 只进 `hanjutv.signals`；不发 `WeightSignal`，不重复计权 |
| `rescode`/`ts`/`lastId`/`nextAxis`/`more` | `hanjutv.doc`，只挂首条 origin |
| 文件整体字节 | `DanmakuBundle.attachments` 的 BlobAttachment（EXACT_BYTE） |
| 元素序号 | `OriginLink` 的 `RecordLocator.Ordinal` |

不消费字段：不建 Tag（无字幕/高级/交互/直播/保护概念）、不置 `send_time`（格式无任何时间戳，`ts` 是服务端响应时刻）、author 留空（无 uid/昵称）、不发 `opacity`（客户端设置）、不发 `BOTTOM`（实测无证据）。非法形态的 `t`/`tp`/`sc`/`lc` 不静默丢失，按实际键集回 `hanjutv.raw`。媒体编号 `pid` 由适配器注入，文件不携带。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `hanjutv.raw` | `t` 原值（含合法值，供字节级回放）、非法形态的 `sc`/`tp`/`lc` 及未知键 |
| `hanjutv.signals` | `lc`（合法计数）、`bc`、`qua` 原值 |
| `hanjutv.style` | `fs`、`sc`、`ec` 原值（渐变双端可逐字节还原） |
| `hanjutv.origin_mode` | `tp` 实测值 1/2 原值 |
| `hanjutv.doc` | `rescode`/`ts`/`lastId`/`nextAxis`/`more`（Wrapped 层同名键加 `data_` 前缀） |
| `dan_any.restored_carrier` | `{"carrier":"dan_any"}`：内嵌还原标记，防二次导出误判为原生 |

载荷 version 均为 `1U`，`data` 为 JSON UTF-8 字节，键序确定以保证导出幂等。

## 导出与有损标记

- 输出形态：官方 Raw envelope `{"rescode":0,"ts":…,"lastId":…,"nextAxis":…,"more":0,"danmus":[item…]}`；item 含 `did`/`t`/`con`/`fs`/`sc`/`ec`/`tp` 及可选 `lc`/`bc`/`qua`，扩展原值优先回放，未建模键从 `hanjutv.raw` 补回。无根级产物客户端信息键。
- 三条路由：带 hanjutv 来源且无 `dan_any.restored_carrier` 标记 → 原生直转（不写 `dan_any`）；内嵌还原标记/无来源/跨格式来源 → `Embed`；升级产物有损或 `Lossy` 策略 → 写 `"lossy"`。
- 跨格式嵌入：每条 item 的 `dan_any` 字段写 `hex(DanmakuRecord)`，重导入经 `content_digest` 复核无损还原；记录 id/语义取内嵌值，did/t/con 等仍作来源定位。
- 有损拒绝：`"lossy"` 产物重导入抛 `AdapterError::LossyReimportRejected`；`dan_any` 字段非字符串按 `MalformedInput` 处理。
