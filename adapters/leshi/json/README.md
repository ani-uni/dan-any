# leshi-json adapter

乐视视频弹幕 JSON：`hd-my.le.com/danmu/list` 的 `{code:200,data:{list:[...],user:[]}}` 响应（纯 JSON 或 `vjs_N(...)` JSONP），item 为固定的 16 键。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.leshi-json`（`LESHI_JSON_ID`） |
| version | `0.1.0` |
| platform | `leshi` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `leshi.json` |

Transformer：`dan_any.transformer.leshi-json`（同为 `leshi.json`）。

`detect()` 依据：根 `code` 为 200（数字或串）+ `data.list` 数组，数组内扫描到任一对象同时含 `start`/`txt`/`color`/`font`/`position` 强签名；空列表需带官方 `data.user` 数组键兜底，避免误判其它平台的空数组。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `_id`（19 位串或数字） | `DanmakuRecord.id` + `source_danmaku.id` + `origin_id_v1` 材料；非法则 Provider 生成 |
| `txt` | `content.body = Text`（原文不 trim；空/缺失跳过 + FieldLoss） |
| `start`（浮点秒） | `time.position_ms`（先按秒判上限再乘 1000，避免回绕）；非法置空 + FieldLoss |
| `position` 1/3/其它 | `appearance.placement` = TOP / BOTTOM / SCROLL_RTL（2/4 与非法值走官方 else 分支滚动并记 FieldLoss） |
| `color`（6 位 hex，大小写双写） | `font.color_argb`；按 ARGB 数值判等以回放原串；`000000` 官方 UI 显示白但标准保留黑 + FieldLoss |
| `font` s/m/l | `font.size_px` = 18/20/24px（官方 CSS `mapFontsize`，非数据字段 → FieldLoss；APK sp 口径不覆盖） |
| `addtime`（Unix 秒） | `send_time`（nanos=0）；越界置空 |
| `uid` | `author.id{domain="leshi"}`；0/空 → 无 author |
| 根/data 其余键 | `leshi.doc`（信封元数据，只挂第一条 origin） |

不消费字段：`from`/`vip`/`version`/`region`/`appid`/`sappid`/`platid`/`type` 官方渲染器完全不读，进 `leshi.signals` + raw，不发 WeightSignal/Tag；`data.user` 恒空不解释；整条 item（含未知键）无条件进 `leshi.raw`。社区 `start/end`、`[leshi]` 后缀、`font=25` 均不采纳（`end` 被官方忽略）。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
|---|---|---|
| `LESHI_EXT_RAW` | `leshi.raw` | 整条原始 item（官方 16 键 + 未知键，按固定键序），导出优先回放 |
| `LESHI_EXT_SIGNALS` | `leshi.signals` | `from`/`vip`/`version`/`region`/`appid`/`sappid`/`platid`/`type` 命名镜像 |
| `LESHI_EXT_DOC` | `leshi.doc` | 信封级根/data 原始 JSON（含根 `code`、`data.user`）及键序元数据（只挂第一条 origin，用于原序重建） |
| `dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | `carrier="dan_any"`，标记语义来自内嵌载体 |
| （`leshi.skipped`，源码字面量） | `leshi.skipped` | 被跳过条目的原始序位与 JSON 值，导出按原序合并回放 |
| `LESHI_DAN_ANY_FIELD` | `dan_any` | 每条 item 的反向载体字段名（`@dan_any.DAN_ANY_KEY`） |

## 导出与有损标记

Transformer 输出官方结构 `{code:200,data:{list:[...],user:[]}}` 的纯 JSON（不伪造 JSONP callback），按 `leshi.doc` 原键序重建。三条路由：

- 原生还原：来源 `platform=leshi`、`format=leshi.json` 且无 `dan_any.restored_carrier` → `leshi.raw` 逐字段优先回放（颜色按 ARGB 数值比对，大小写不误判为编辑）；升级产物且有损标记强制 `"lossy"`。
- 跨格式嵌入：无来源/内嵌还原/其它格式来源 → `Embed` 写 `dan_any=hex(DanmakuRecord)`。
- 有损：强制 `Lossy` 模式或升级产物有损 → `dan_any="lossy"`，重导入抛 `AdapterError::LossyReimportRejected`。

原始字节整块进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal 定位；有 FieldLoss 的 origin semantic fidelity = PARTIAL，否则 EXACT_SEMANTIC。
