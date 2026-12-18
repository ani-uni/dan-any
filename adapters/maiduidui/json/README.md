# maiduidui-json adapter

埋堆堆 / TVB 港剧弹幕 JSON：`mob.mddcloud.com.cn/api/barrage/vodBarrage396.action` 的 `{"msgType":0,"msg":...,"data":[{"times":N,"barrageList":[...]}]}` 响应（也接受根级 `barrageList`、裸条目数组）。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.maiduidui-json`（`MAIDUIDUI_JSON_ID`） |
| version | `0.1.0` |
| platform | `maiduidui` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `maiduidui.json` |

Transformer：`dan_any.transformer.maiduidui-json`（同为 `maiduidui.json`）。

`detect()` 依据：条目扫描到同时含 `uuid`/`content`/`times`/`colorList`/`barrageUuid` 的对象；`data` 必须是含 `barrageList` 的桶数组，空数组需 `msgType`+`msg` 兜底（避免误判 dplayer 的 `{code,data:[...]}`）。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `uuid` | `DanmakuRecord.id` + `source_danmaku.id` + `origin_id_v1` 材料（官方全局唯一） |
| `times`（秒，桶窗口 `[times-4, times+55]`） | `time.position_ms = ×1000`；非法置空 + FieldLoss；60 秒步进重叠 4 桶按 uuid 去重 |
| `content` | `content.body = Text`；`$$TOKEN$$` 表情占位原样保留（只有官方资源表能渲染）；空文本跳过 + FieldLoss |
| `colorList[0]` | `font.color_argb`（必须取首色：`color` 是 @Deprecated，barrageUuid=8/9 时恒为 `#FFFFFF` 占位，与真实首色不同） |
| `colorList`（多色） | `font.gradient`（均匀色标）；官方渐变**不上屏**（`getColorIntArray` 只用于发送预览/合并计数/会员提示，上屏取 `getStartColorInt`），全数组进 `maiduidui.style` |
| `barrageUuid` 1–9 | 配色方案 ID（不是弹幕类型），只进 `maiduidui.style` |
| `memberUuid` | `author.id{domain="maiduidui"}`；空串省略 author 但原值留在 raw |
| `roleUuid`/`roleName`/`roleImage` | 官方有值时渲染为 `roleName + "：" + content` + 头像；v3 Author 无 name 位，原值进 `maiduidui.role`、标准侧不伪造；实测全空 |
| 位置 | 恒 `PLACEMENT_SCROLL_RTL`：官方唯一入屏函数只调 `createDanmaku(1,...)`，无位置字段、发送面板无位置选择器；不是信息丢失，不记 FieldLoss |

不消费字段：`color`（@Deprecated，只用 raw 回放）、`isBarrageEmoji`/`emojiUuidList`（token 与 ID 非双射，只作原值，不翻译占位）、`likeNum`/`unLikeNum`（点赞计数，无权重公式，不发 WeightSignal）、`vodUuid`/`sactionUuid`（由调用方注入 media_id）。不发 `size_px`（固定 dp18 + 客户端档位）、不发 `opacity`（DM_ALPHA 是本地 seek bar）、不建 Tag、不置 `send_time`（格式无时间戳字段）。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
|---|---|---|
| `MAIDUIDUI_EXT_RAW` | `maiduidui.raw` | `times` 原值、`color`（弃用字段）、`memberUuid`（含空串）、`vodUuid`/`sactionUuid` 及未知/非法形态字段；导出主来源 |
| `MAIDUIDUI_EXT_STYLE` | `maiduidui.style` | `colorList`（完整数组）、`barrageUuid`（配色方案 ID，合法取值才写） |
| `MAIDUIDUI_EXT_EMOJI` | `maiduidui.emoji` | `isBarrageEmoji`、`emojiUuidList`（合法数值数组，原值保留） |
| `MAIDUIDUI_EXT_SIGNALS` | `maiduidui.signals` | `likeNum`、`unLikeNum`（合法非负计数镜像） |
| `MAIDUIDUI_EXT_ROLE` | `maiduidui.role` | `roleUuid`/`roleName`/`roleImage`（非空串才写） |
| `@dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | `carrier="dan_any"`，标记语义来自内嵌还原 |
| `MAIDUIDUI_DAN_ANY_FIELD` | `dan_any` | 每条 item 的反向载体字段名 |

形态不符的值（如 `colorList:"abc"`、`barrageUuid:2.5`）按"专用载荷是否真的收下"动态回落到 `maiduidui.raw`，不静默丢弃。

## 导出与有损标记

Transformer 输出官方桶状 JSON：`{"msgType":0,"msg":"操作成功","data":[{"times":N,"barrageList":[...]}, ...]}`，按记录时间重建每秒一桶、升序；原值优先取扩展（含颜色双色完整回放）。三条路由：

- 原生还原：`platform=maiduidui`、`format=maiduidui.json` 且无 `dan_any.restored_carrier` → 不写 `dan_any`，逐字回放 item。
- 跨格式嵌入：无来源/内嵌还原/其它格式来源 → 默认 `Embed` 写 `dan_any=hex(DanmakuRecord)`（经 `content_digest` 复核无损还原）；还原载体来源每次导出强制重嵌。
- 有损：`Lossy` 模式或升级产物有损 → `dan_any="lossy"`，重导入抛 `AdapterError::LossyReimportRejected`。

原始整份字节进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal 定位；有 FieldLoss 的 origin semantic fidelity = PARTIAL。
