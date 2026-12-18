# iqiyi-xml adapter

爱奇艺弹幕 XML：线上 `.z` 段经 zlib 解压后的明文 `<danmu>` 文档，`<list>` 内每条 `<bulletInfo>` 为一条弹幕；解压与格式识别由外部统一解析器负责，本模块只处理明文 XML。另有 PB 载体（`iqiyi.pb`，对应 `.br` 段），由独立模块处理。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.iqiyi-xml`（`IQIYI_XML_ID`） |
| version | `0.1.0` |
| platform | `iqiyi` |
| carrier | `xml` |
| format_version | `None` |
| source | `None` |
| format_string() | `iqiyi.xml` |

Transformer：`dan_any.transformer.iqiyi-xml`（同为 `iqiyi.xml`）。

`detect()` 依据：明文前 4096 字节同时出现 `<danmu` 与 `bulletInfo`，仅作强签名提示，仍以解析为准；`code` 非空且非 `A00000` 视为 MalformedInput。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `contentId` | `source_danmaku.id` + `origin_id_v1` 材料 + `dan_any.platform_id`；前 13 位毫秒推导 `send_time`（XML 无 `addTime`）；`DanmakuRecord.id` 由 `RecordIdProvider` 生成，缺失时回退 `DigestOriginTracker` 且 `source_danmaku = None` |
| `content` | `content.body = Text`；空文本跳过 + FieldLoss；`specialEffectType`∈{1,2,3} 走 `Native` + `TAG_ADVANCED` |
| `showTime`（整数秒） | `time.position_ms = ×1000`；非法置空 + FieldLoss |
| `contentType` | `appearance.placement` 唯一依据：0/2/8/9→SCROLL_RTL、100/108→TOP、200/208→BOTTOM；10/305/未知→UNSPECIFIED + FieldLoss（官方虽按滚动渲染，v3 不替平台猜测） |
| `position` | 不作定位依据；原值进 `iqiyi.position`，与 `contentType` 原始值不一致时记 FieldLoss |
| `color`（6 位 hex） | `font.color_argb`；非法回退 `#FFFFFF` + FieldLoss（官方 `validateAndFormatColor` 同行为） |
| `font` | 不进 `size_px`（官方渲染不读，实为样式组合 ID），原值保留 |
| `opacity`（0–10） | 不进 `FontStyle.opacity`（v3 尺度 0–100），原值保留 |
| `parentId` ≠ `0` | `classification.tags` 加 `TAG_INTERACTIVE` |
| `userInfo.uid` | `author.id{domain="iqiyi"}`；空 → `anonymous` |
| `likeCount`/`plusCount`/`dissCount` + `scoreLevel` | `WeightSignal`（算法 `dan_any.iqiyi.convert` / `v1-percentile`，分档 95 百分位），原值进 `iqiyi.signals` |
| 文档级 `code`/`sum`/`validSum`/`duration`/`ts`/`makeVersion` | `iqiyi.doc`，只挂第一条 origin |

不消费字段（全部原样进 `iqiyi.raw` 或 `iqiyi.user` / `iqiyi.min_version`，不猜语义）：`background`、`gagEventId`/`gagResources`、`isReply`、`vipLevel`、`senderAvatar`/`udid`/`avatar*`/`nameColor`、`isShowLike`、`minVersion` 子级、`mentionedTvid`/`mentionedTitle`、`subType`、`src`、`spoilerGuess`、`halfScreenShow`、`theme*`、`emotionType`、`rhyme*`、`window`、`legendary*`、`isShowLikeTest`、`score`、`plantGrassInfo`/`extMap`/`activityId`、`hitMaskWord`、`abTestList`、`btnType`/`btnExtJson`、`isDirty`、`colorInfo`（渐变/描边 JSON，原值保留）、`totalCommentCount`/`commentCount`、`randomOffset`、`clientExt`、`bulletPictureJson`、`imageEmotionType`、`wJDuplicateGroupName` 等；`<danAny>` 是私有反向载体，不作为源弹幕字段。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
|---|---|---|
| `IQIYI_EXT_RAW` | `iqiyi.raw` | `<bulletInfo>` 全部原始子元素文本（排除 `<danAny>` 载体、userInfo/minVersion 子级），含未建模字段 |
| `IQIYI_EXT_USER` | `iqiyi.user` | `userInfo` 全量原始子字段（昵称/头像/udid/会员等级等） |
| `IQIYI_EXT_MIN_VERSION` | `iqiyi.min_version` | `minVersion` 子级（iPhone/iPad/GPhone/GPad），单独持久化保证往返 |
| `IQIYI_EXT_DOC` | `iqiyi.doc` | 段级元数据 `code`/`sum`/`valid_sum`/`duration`/`ts`/`make_version` |
| `IQIYI_EXT_POSITION` | `iqiyi.position` | `contentType`/`position` 原始值（定位依据与不一致证据） |
| `IQIYI_EXT_SIGNALS` | `iqiyi.signals` | `likeCount`/`plusCount`/`dissCount`/`scoreLevel` 原始信号 |
| `IQIYI_UPGRADE_TIP_TYPE` | `dan_any.upgrade.tip` | v1/v2 升级产物标记（`meassage`/`version`/`data`，来自文档级 `<danuni>`） |

## 导出与有损标记

Transformer 输出官方形态的 XML：`<danmu><code>A00000</code><dan_any .../>...<bulletInfo>...</bulletInfo>...</danmu>`。doc 级私有元素 `<dan_any client="dan-any" impl="mbt" version="0.1.0" transformer="dan_any.transformer.iqiyi-xml" transformer_version="0.1.0" data="..." />` 是产物客户端标记（导入时仅记 note）；记录级私有元素 `<danAny>`（官方按元素名取值、未知元素忽略）承载反向转换：元素文本为 `lossy` 或 `hex(DanmakuRecord)`。PB 同平台载体对应私有字段 `dan_any_ext=1000`（记录级载体）与 `dan_any_client=1001`（客户端标记），远高于官方已用最大字段号 73。

- 原生还原：来源 `format` 为 `iqiyi.xml`/`iqiyi.pb` 且不带 `dan_any.restored_carrier` 时按官方字段序回放（`contentType`、`font`/`opacity` 原值取扩展，缺省 14/5；`addTime` 由 `send_time` 写出，XML 旧格式本无该元素），不写 `<danAny>`；v1/v2 升级产物且运行时检出有损强制写 `"lossy"`。导出按 Native > Restored > Foreign 选择主来源。
- 跨格式嵌入：无 iqiyi 原生来源或带 `dan_any.restored_carrier` 的 Restored 来源按策略处理，`Embed` 写 `<danAny>`= `hex(DanmakuRecord)`，`Lossy` 写 `"lossy"`，`Pure` 省略。
- 还原身份：重导入内嵌记录经 `content_digest` 复核无损还原，生成统一 Restored origin（无 `source_danmaku`/`source_author`/`dan_any.platform_id`，`origin_id` 按 `restored:<record.id>` / `anonymous` 构造，`ByteRange` 定位）。
- 有损拒绝：记录级 `<danAny>` 为 `lossy` 时重导入抛 `AdapterError::LossyReimportRejected`；载体损坏抛 `MalformedInput`。
- 原始整份字节进 `BlobAttachment`（EXACT_BYTE），每条 `<bulletInfo>` 用 ByteRange 定位；有 FieldLoss 时记录 semantic fidelity = PARTIAL，否则 EXACT_SEMANTIC。
