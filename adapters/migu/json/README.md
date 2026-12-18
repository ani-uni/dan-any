# migu-json adapter

咪咕视频弹幕 JSON：`webapi.miguvideo.com/gateway/live_barrage/videox/barrage/v2/list/...` 解密后的 `{"code":200,"body":{"result":[...]}}`（30 秒分片；也接受根级 `result`、裸条目数组）。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.migu-json`（`MIGU_JSON_ID`） |
| version | `0.1.0` |
| platform | `migu` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `migu.json` |

Transformer：`dan_any.transformer.migu-json`（同为 `migu.json`）。

`detect()` 依据：目标数组中扫描到同时含 `msg`/`playtime`/`type`/`textcolor`/`uid` 的对象（五元组合为咪咕独有）；`body.result`/`result` 容器含空数组也接受，可选字段（如 `colorList`）不纳入签名以免识别不了自身产物。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `commentId`（22 位十进制串） | `DanmakuRecord.id` + `source_danmaku.id`；按字符串回放，过 Double 会丢精度 |
| `msg` | `content.body = Text`（空/纯空白跳过 + FieldLoss） |
| `playtime`（整秒） | `time.position_ms = ×1000`；非法置空 + FieldLoss |
| `type` "4"/"5"/其余 | `appearance.placement` = BOTTOM / TOP / SCROLL_RTL（4/5 真出现，社区写死滚动是错的；全值有确定映射，不记 FieldLoss） |
| `textcolor` 空/`FFFFFF` | `font.color_argb = #FBFFFF`（官方 `DMK_Util` 归一化）；带 `#` 的 `#FFFFFF` 保持纯白 |
| `colorList`（逗号分隔多色） | `font.color_argb` 取首色 + `font.gradient`（水平向右，angle=90）；官方渐变**真实上屏**（官网 CSS `linear-gradient` + APK `LinearGradient`），方向坐标 `SPoint*/EPoint*` 原值进 `migu.style` |
| `uid` | `author.id{domain="migu"}` |
| `tsl`（毫秒墙钟） | `send_time`；越界置空 |
| `numid` / `pId` | 由调用方注入 `source_media.media_id` |

不消费字段：`ts`（15 位语义未知串）、`vipLevel`、`pic`、`aiScore`/`l`/`z`、`hasLike`/`isComment` → `migu.meta`；`CStart`/`CEnd`（渐变首末色）、`SPointX/Y`/`EPointX/Y`（含小写变体）→ `migu.style`；`praiseCount`/`hp`/`priority` → `migu.signals`，不发 WeightSignal（点赞计数无官方换算公式），前端 `prior`/`score` 只用于同刻排序；`textsize` 不被官方渲染读取 → 不发 `size_px`；`customOpacity` 是本地设置 → 不发 `opacity`；不建 Tag。官方 `result` 不按时间排序，导出按记录原序回放。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
|---|---|---|
| `MIGU_EXT_RAW` | `migu.raw` | `playtime`/`type`/`uid`/`tsl` 原值镜像（保数字/字符串形态与非法值）、`textsize` 及未知/形态不符的值 |
| `MIGU_EXT_STYLE` | `migu.style` | `textcolor`/`colorList`/`CStart`/`CEnd`/`SPointX`/`SPointY`/`EPointX`/`EPointY`（大小写两种写法成对处理，非法形态回落 raw） |
| `MIGU_EXT_SIGNALS` | `migu.signals` | `praiseCount`/`hp`/`priority` 原值 |
| `MIGU_EXT_META` | `migu.meta` | `numid`/`ts`/`vipLevel`/`pic`/`aiScore`/`l`/`z`/`hasLike`/`isComment`/`uname`/`curtime`/`contentstarttime`/`level`/`gift*` 等 |
| `@dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | `carrier="dan_any"`，标记语义来自内嵌还原 |
| `MIGU_DAN_ANY_FIELD` | `dan_any` | 每条 item 的反向载体字段名 |

## 导出与有损标记

Transformer 输出官方解密后形态：`{"code":200,"message":null,"body":{"result":[...]}}`；`result` 为扁平数组（非分桶），按 `playtime` 升序；`commentId` 按字符串形态原样回放。三条路由：

- 原生还原：`platform=migu`、`format=migu.json` 且无 `dan_any.restored_carrier` → 原值优先回放，不写 `dan_any`。
- 跨格式嵌入：无来源/内嵌还原/其它格式来源 → 默认 `Embed` 写 `dan_any=hex(DanmakuRecord)`（经 `content_digest` 复核无损还原）。
- 有损：`Lossy` 模式或升级产物有损 → `dan_any="lossy"`，重导入抛 `AdapterError::LossyReimportRejected`。

原始整份字节进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal 定位；有 FieldLoss 的 origin semantic fidelity = PARTIAL。
