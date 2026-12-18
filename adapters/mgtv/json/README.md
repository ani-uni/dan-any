# mgtv-json adapter

芒果TV（hunantv/imgo）弹幕 JSON：CDN 60 秒分片 `{bullet-ali,bullet-ws}.hitv.com/.../{page}.json`、`cdn/opbarrage`、`rdbarrage` 三种同构信封，均为 `{"status":0,"msg":...,"seq":...,"data":{"next","interval","total"?,"items":[...]}}`；无 protobuf 载体。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.mgtv-json`（`MGTV_JSON_ID`） |
| version | `0.1.0` |
| platform | `mgtv` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `mgtv.json` |

Transformer：`dan_any.transformer.mgtv-json`（同为 `mgtv.json`）。

`detect()` 依据：根对象含数字/非空串 `status`，且 `data.items` 是数组；仅凭 `data.items` 不足以命中（避免误判 leshi/hongguo），`getctlbarrage` 配置接口无 `items` 也不命中。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `ids`（string） | `source_danmaku.id` + `origin_id_v1` 材料；`id`（int64 > 2^53）不解析数字，只进 raw |
| `uid`（0 → anonymous） | `author.id{domain="mgtv"}`；全程 Int64（实测 183/342 条超 2^31） |
| `content` | `content.body`：普通 → Text；特殊渲染 type → Native；空文本跳过 + FieldLoss |
| `time`（毫秒） | `time.position_ms`（整数直取）；非法置空 + FieldLoss |
| `v2_position` 0/缺省/1/2 | `appearance.placement` = SCROLL_RTL / TOP / BOTTOM；越界 → UNSPECIFIED + FieldLoss（不静默折叠） |
| `v2_color.color_left` | `font.color_argb`（三通道合法才用）；左下含 -1 哨兵/越界 → 不置 + FieldLoss |
| `v2_color.color_right` | 三通道全 -1 = 纯色；否则渐变 → `font.gradient`（双端色标），完整双端进 `mgtv.color`；左端非法或渐变端点含非法通道时记 FieldLoss |
| `type`（36 值分类枚举，含负数本地镜像） | `classification.tags`：角色/明星/AI官方/明星语音/文字（2/3/4/5/6）→ `TAG_INTERACTIVE`；广告/像素/勋章/灯牌/波浪/三段式/PK 等（1/7/8/9/11–20 及对应负数本地镜像）→ `TAG_ADVANCED` + Native；普通/直播无 tag；原值进 raw |
| `uname` | `author.name`（角色/明星弹幕才有） |
| 无发送时间字段 | `send_time` 不置（v2 填导入时刻属伪造） |

不消费字段：`v2_up_count`/`up`/`up_out`/`isPraised` 原始热度信号进 `mgtv.signals`，**不发 WeightSignal**（v2 的 `ceil(log2(n+1))` 是自造公式）；`v2_background`（任一分量 -1 = 不画背景）、`v2_hovering`（秒，官方 ×1000）、`barrageTextSize`/`alpha`/`duration` 进 `mgtv.render`；`themeId`/`flag`/`badge*`/`medal*`/`typeData`/`canvasImg`/`voice_url` 进 `mgtv.decor`；广告版式 `left`/`top`/`right`/`bottom`/`padding`/`canScale`/`adFirstDuration`/`adFirstView`/`adView` 进 `mgtv.ad_layout`；头像/头像框/PK/本地标记/未知键进 `mgtv.raw`。不发 `size_px`（字号来自用户设置）、不发 `opacity`（整体透明度本地设置）。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
|---|---|---|
| `MGTV_EXT_RAW` | `mgtv.raw` | 未被专用载荷实际收下的原始字段（`id`/`uuid`/`type`/`up_out`/`avatar*`/`extInfo`/未知键等），形态不符的值动态回落到此 |
| `MGTV_EXT_COLOR` | `mgtv.color` | 原始 `color_left`/`color_right`/`color_content` |
| `MGTV_EXT_BACKGROUND` | `mgtv.background` | 原始 `v2_background` 对象 |
| `MGTV_EXT_SIGNALS` | `mgtv.signals` | `v2_up_count`/`up`/`up_out`/`isPraised` |
| `MGTV_EXT_DECOR` | `mgtv.decor` | `theme_id`/`flag`/`theme_kind`/`medal_id`/`medal_level`/`badge_bg`/`badge_icon`/`badge_title`/`type_data`/`canvas_img`/`voice_url` |
| `MGTV_EXT_RENDER` | `mgtv.render` | `hovering_seconds`（来自 `v2_hovering`）、`duration`、`alpha`、`barrage_text_size` |
| `MGTV_EXT_AD_LAYOUT` | `mgtv.ad_layout` | 广告弹幕坐标/版式/首屏控制九个键 |
| `MGTV_EXT_DOC` | `mgtv.doc` | 信封级 `status`/`msg`/`seq`/`next`/`interval`/`total` + 抽取来源标识 |
| `@dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | 标记语义来自 `dan_any` 内嵌（内嵌还原时仍需回放载体，否则二次导出丢 TAG_ADVANCED） |
| `MGTV_DAN_ANY_FIELD` | `dan_any` | 每条 item 的反向载体字段名 |
| `MGTV_UPGRADE_TIP_TYPE` | `dan_any.upgrade.tip` | v1/v2 升级产物有损判定 |

## 导出与有损标记

Transformer 输出与 `cdn/opbarrage` 同构的 JSON：`{"status":0,"msg":"","seq":"","data":{"next":...,"interval":60,"total":N,"items":[...]},"dan_any":{客户端信息}}`，根级 `dan_any` 是产物客户端标记（`client`/`impl`/`version`/`transformer`/`transformer_version`/`data`）。三条路由：

- 原生还原：`platform=mgtv`、`format=mgtv.json` 且无 `dan_any.restored_carrier` → 原生字段优先回放（raw 与各专用载荷逐字段核对），不写 per-item `dan_any`；升级产物有损强制 `"lossy"`。
- 跨格式嵌入：无来源/内嵌还原/其它格式来源 → 默认 `Embed` 写 `dan_any=hex(DanmakuRecord)`；还原标记的记录每次导出强制重嵌。
- 有损：`Lossy` 模式写 `dan_any="lossy"`，重导入抛 `AdapterError::LossyReimportRejected`。

原始整份字节进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal 定位；`id` 超 2^53 时导出不写数字 `id`，只用 `ids` 串保身份。
