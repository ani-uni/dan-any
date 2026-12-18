# youku-json adapter

优酷（Youku）弹幕 JSON 适配器：兼容两条官方通道的三种响应形态——mtop 原始响应（`data.result` 是 JSON 字符串需二次解析）、mtop 内层（`data.result` 是数组）、CDN 分片（`data.list` 是数组），三者 item 结构同构。签名盐官方 APK 与网页组件不同（APK 盐有效、网页盐恒失败）；APK 内无 `.proto`，只有 JSON。

## 元信息字段

| 字段 | 值 |
|---|---|
| `id` | `dan_any.adapter.youku-json`（转换器：`dan_any.transformer.youku-json`） |
| `version` | `0.1.0` |
| `platform` | `youku` |
| `carrier` | `json` |
| `format_version` | `None` |
| `source` | `None` |

detect 依据：三个信封的条目数组中首个对象同时含 `playat` 与 `propertis`（或导出产物的 `dan_any` 载体）；扫描非对象元素后判定，已核对不与 mgtv / tencent / ddplay / baha / dplayer / artplayer 的 JSON 冲突。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 | 说明 |
|---|---|---|
| `id` | `OriginRecord.source_danmaku.id` | 数字优先、字符串兜底，全程 Int64 安全 |
| `content` | `data.content.body.Text` / `Native` | 空/纯空白跳过并记 FieldLoss；皮肤/特效走 Native + `TAG_ADVANCED` |
| `playat` | `data.time.position_ms` | 单位毫秒，整数直取；非法则 time 置空并记 FieldLoss |
| `propertis.pos` | `data.appearance.placement` | 官方映射 4→TOP、6→BOTTOM、其余→SCROLL_RTL；网页强制滚动属渲染端策略 |
| `propertis.color` | `data.appearance.font.color_argb` | 十进制/字符串值补 FF alpha；缺省不伪造 |
| `propertis.size` / `propertis.alpha` | — | 官方 APK 与网页组件均不读（字号是本地设置、alpha 恒 1），原值只进 `youku.style` |
| `createtime` | `data.send_time` | 北京时间（UTC+8）解析为 Unix 秒、nanos=0；解析失败不置 |
| `uid` | `data.author.id{domain="youku"}` | 空/`0` 记为 `anonymous`；不与 `ouid`/`uid2` 合并 |
| `iid` | `OriginRecord.source_media.media_id` | 适配器配置 `media_id` 兜底 |
| `extFields.voteUp` | — | 无官方权重合成公式，不发 `WeightSignal`；原值进 `youku.signals` |
| 回复字段（`rootId` 等） | — | 只进 `youku.reply`，不建 `DanmakuRelation` |
| 渐变/皮肤/特效键 | TAG_ADVANCED + Native | 原值进 `youku.color` / `youku.skin` / `youku.effect` |
| 信封字段（code/cost/scm/count/api/ret 等） | — | 进 `youku.doc` |

不消费为标准语义的字段：`ouid` / `uid2`、`aid`、`ct` / `level` / `lid` / `mat` / `status` / `type` / `ver` / `likeShow` / `showDigRank` / `replies`、`extFields.grade` / `aigc`、未建模的 `propertis` 键等；全部按形态分流进扩展，不伪造缺失字段。

## 扩展载荷字段

| `payload_type` | 内容 |
|---|---|
| `youku.raw` | 未单独建模的顶层 item 原值（含形态不符的 `propertis` / `createtime` / `uid`） |
| `youku.signals` | `extFields` 子键原值（voteUp/grade/aigc 等） |
| `youku.color` | color / gradientColors / color2 / colorId / flowLight* 等颜色字段 |
| `youku.style` | size / alpha / appVersion / stream 及原始 `property_raw` 串 |
| `youku.skin` | skinType / skinId / skinAvatar / cosplayRoleId |
| `youku.reply` | rootId / parentId / refId / replyFlag / replyId / replyUid / replyContent |
| `youku.effect` | effect / smks / dmflag / markSource / 特效与品牌标记等 |
| `youku.media` | aid / iid 副本 |
| `youku.prop` | `propertis` 内未被专用载荷收下的键（如 pos、stroke、highlight） |
| `youku.doc` | envelope 级元数据（mtop / CDN 两通道共读键集） |
| `dan_any.restored_carrier` | 标记语义来自 `dan_any` 内嵌载体 |

## 导出与有损标记

- 输出形态为 mtop 内层信封；`propertis` 优先整段回放 `youku.style.property_raw`，否则按扩展原值重建（源侧无该键时 Embed/Lossy 不合成，Pure 合成以保持可识别）。`id` 写十进制字符串，`createtime` 按北京时间格式化；`size_px` / `opacity` / `bold` 不写，`SCROLL_LTR` 折叠为 `pos=3`。
- 原生 youku 来源且非还原标记：直接还原、不写载体；跨格式/无来源/内嵌还原：`dan_any=hex(DanmakuRecord)`；升级有损或 Lossy 模式：`dan_any="lossy"`，重导入以 `LossyReimportRejected` 拒绝。
- 整块原始字节进附件（`EXACT_BYTE`）、记录级 `Ordinal` 定位；空文本、非法 `playat`、`propertis` / `createtime` 解析失败等记 FieldLoss，语义保真降为 `PARTIAL`。
