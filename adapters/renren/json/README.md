# renren-json adapter

人人视频弹幕 JSON：静态 CDN `static-dm.yichengwlkj.com/v1/produce/danmu/EPISODE/<id>` 的根级裸数组 `[{d,p,a,e}, ...]` 与动态 `/m-station/danmu/list` 的 `{requestId,code,msg,recordsTotal,data:{danmuList,guide}}`（也接受剥出的 `danmuList`/`data` 包装）。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.renren-json`（`RENREN_JSON_ID`） |
| version | `0.1.0` |
| platform | `renren` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `renren.json` |

Transformer：`dan_any.transformer.renren-json`（同为 `renren.json`）。

`detect()` 依据：数组或 `danmuList` 内扫描到 `d` 为字符串且含 `p`/`a`/`e` 任一键的对象；空列表须带 `code`/`msg`/`requestId` 等官方伴随键才认，避免误判普通文本对象数组。

## 源格式字段 → v3 映射

`p` 是 11 段 CSV（官方 Web 解析器命名），当前 Web **只消费 `d`、`p[0]`、`p[3]`**：

| 源字段 | v3 目标 |
|---|---|
| `d` | `content.body = Text`（空文本跳过 + FieldLoss，原条目按序保留） |
| `p[0]`（秒，可小数） | `time.position_ms`（十进制精确换算，不经 Double）；非法置空 + FieldLoss |
| `p[3]`（十进制 RGB） | `font.color_argb`（补 FF alpha）；非法置空 + FieldLoss |
| `p[4]`（createTime，13 位毫秒） | `send_time`；0/越界不伪造 |
| `p[6]`（authorId） | `author.id{domain="renren"}` |
| `p[7]`（danmuId） | `DanmakuRecord.id` + `source_danmaku.id`；缺失用 Provider 生成 |
| `p[1]`（type）/ `p[5]`（fixedType） | **不映射位置**（Web 解析但不参与渲染），进 `renren.layout`；标准恒 SCROLL_RTL |
| `p[2]`（fontSize） | **不发 size_px**（解析但未应用，字号是用户全局设置），进 `renren.style` |
| `p[8]`（level）/ `p[10]`（likeCount） | 不建等级、不发 WeightSignal，进 `renren.signals` |
| `p[9]`（style） | 不建高级 Tag（未参与渲染），进 `renren.style` |
| `a`（头像 URL） | Author 无头像位，进 `renren.author` |
| `e`（语义未知） | 不猜，进 `renren.raw` |

整段 `p` 原串无条件进 `renren.raw`，原生导出逐字回放（207 条真实样本逐字节一致）。VIP 金色是 `p[3]=14463824`（#DCB350）的颜色派生效果，不是独立弹幕类型，不建 Tag。官方 APK 10.40.2 为爱加密壳、真实 DEX 不可恢复，APK 的“可能能力”不写成已知语义。前置广告时长偏移由独立插件 `plugins/ad-offset` 处理，不属于 adapter。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
|---|---|---|
| `RENREN_EXT_RAW` | `renren.raw` | 完整 `p` 原串、`e`、未知键、非法形态值；导出主来源 |
| `RENREN_EXT_LAYOUT` | `renren.layout` | `type`（p[1]）、`fixed_type`（p[5]）命名镜像 |
| `RENREN_EXT_STYLE` | `renren.style` | `font_size`（p[2]）、`style`（p[9]）命名镜像 |
| `RENREN_EXT_SIGNALS` | `renren.signals` | `level`（p[8]）、`like_count`（p[10]）命名镜像 |
| `RENREN_EXT_AUTHOR` | `renren.author` | `avatar`（`a` 原值） |
| `RENREN_EXT_DOC` | `renren.doc` | 动态信封元数据（`requestId`/`code`/`msg`/`recordsTotal`/`guide` 等）+ envelope 形态标识 |
| `RENREN_EXT_SKIPPED` | `renren.skipped` | 被跳过条目（空文本/非对象/d 缺失）的序位与原始 JSON，导出按原序合并回放 |
| `@dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | `carrier="dan_any"`，标记语义来自内嵌还原 |
| `RENREN_DAN_ANY_FIELD` | `dan_any` | 每条 item 的反向载体字段名 |

## 导出与有损标记

Transformer 默认输出静态根级裸数组 `[{d,p,a,e}, ...]`；导入动态/`danmuList` 包装时按 `renren.doc` 的 envelope 形态重建对应动态根对象（含空列表导出静态 `[]`）。三条路由：

- 原生还原：`platform=renren`、`format=renren.json` 且无 `dan_any.restored_carrier` → 直接回放原始 `p` 原串，不写 `dan_any`；升级产物有损强制 `"lossy"`。
- 跨格式嵌入：无来源/内嵌还原/其它格式来源 → 默认 `Embed` 写 `dan_any=hex(DanmakuRecord)`（经 `content_digest` 复核无损还原）。
- 有损：`Lossy` 模式或升级产物有损 → `dan_any="lossy"`，重导入抛 `AdapterError::LossyReimportRejected`。

原始整份字节进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal 定位；有 FieldLoss 的 origin semantic fidelity = PARTIAL。
