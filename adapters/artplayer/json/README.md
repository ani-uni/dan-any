# artplayer-json adapter

ArtPlayer 弹幕插件（artplayer-plugin-danmuku）JSON，接受官方 `danmuku` 条目裸数组及 v2 导出包装对象 `{"danmuku":[...], ...}`。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.artplayer-json` |
| platform | `artplayer` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `artplayer.json` |

Transformer：`dan_any.transformer.artplayer-json`（`format_string()` 同为 `artplayer.json`）。

detect 命中依据：字节含 `"danmuku"`/`"danmaku"`/`"text"` 之一，且解析后顶层为数组（空数组也命中）或对象的 `danmuku` 数组，其首元素含 `text` 且不含 `m`（排除 ddplay）。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `id`（官方 optional string） | `DanmakuRecord.id` + `source_danmaku.id`；空/缺失则生成记录 id 且不设 `source_danmaku`。无官方 id 时 `origin_id_v1` 的 `danmaku_id` 用 `@identity.DigestOriginTracker` 生成 `digest:<sha256>:<occ>` |
| `text` | `content.body = Text`（空/纯空白整条跳过 + FieldLoss）；有 `border:true` 或 `style` 对象时改为 `Native(text)` 并打 `TAG_ADVANCED` |
| `time`（秒，可带小数） | `time.position_ms`（十进制精确舍入）；缺省/`0`/falsy 置空不伪造（官方会取加载时刻+0.5s，运行时不确定） |
| `mode` 0/1/2 | `placement` = SCROLL_RTL / TOP / BOTTOM；非 0/1/2 整条跳过 + FieldLoss（官方 emit 直接丢弃） |
| `color`（CSS 颜色串） | 可无损解析的 `#RGB`/`#RRGGBB`/无 `#` 形态 → `font.color_argb`；其它 CSS 形态不映射 + FieldLoss，原串进 `artplayer.color` |
| `border`（bool）/ `style`（object） | `artplayer.style` 扩展 + `TAG_ADVANCED` + `Native` 内容（v2 modeExtCheck） |
| 适配器入参 `player_id` | `source_media{platform="artplayer", media_id}`（文件自身不携带） |

明确不映射到标准语义的字段：无 `size_px`（插件 `fontSize=25` 是播放器级设置，非条目字段）、无 `send_time`（v2 填导入时刻属伪造）、无 WeightSignal（v2 填默认 0 属伪造）、作者固定 `anonymous`（条目无作者字段）；根级 `danuni` 升级提示原样进 `dan_any.upgrade.tip` 扩展并仅记 note。

## 扩展载荷字段

| payload_type | 内部键与含义 |
|---|---|
| `artplayer.style` | `border`（bool）/ `style`（CSS 属性对象）原值（v2 ExtraArtplayer 对齐） |
| `artplayer.color` | `color` 原始 CSS 串（非 hex 形态也原样保留） |
| `artplayer.extra` | `mode` 原始整数（导出时与当前 Placement 一致才回放） |
| `dan_any.restored_carrier` | 标准恢复载体标记：该 `OriginRecord` 的语义由 dan_any 内嵌载体无损还原（不建立外层平台身份） |
| `dan_any.upgrade.tip` | core 归属（`platform="danuni"`）；v1/v2 升级产物提示 `{meassage,version,data}` |

## 导出与有损标记

Transformer 输出 v2 包装对象形态：`{"dan_any":{客户端信息},"danmuku":[{text,time,mode,color,border,style[,id][,dan_any]}, ...]}`。`time` 按毫秒转十进制秒原文（如 `65`/`65.5`/`65.012`），`mode` 优先回放 `artplayer.extra.mode`（与当前 Placement 一致才采用），否则 TOP=1/BOTTOM=2/其余=0（SCROLL_LTR 折叠为 0）；`color` 恒 `#RRGGBB` 大写，原串可解析且与当前 `color_argb` 一致时保留原形态；`border`/`style` 从 `artplayer.style` 还原，缺失写 `false`/`{}`；`id` 仅在原生来源带官方 id（`source_danmaku` 存在）或无/异域来源时写记录 ID，原生无官方 id 与 Restored 来源不回写合成 id。格式边界：`send_time` 不进导出、`size_px` 无载体。

导出策略统一为 `@adapter_api.ExportEmbedPolicy`（`Embed`/`Lossy`/`Pure`），按 `Native > Restored > Foreign` 优先级选主来源（`@dan_any.select_primary_origins`），由 `@dan_any.resolve_carrier_action` 决定 `dan_any` 字段：Native 不写载体（升级产物且运行时查出有损写 `"lossy"`）；Restored/Foreign 在 `Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原），`Lossy` 写 `"lossy"`，`Pure` 省略。Restored 来源在 Embed 模式再次导出时继续内嵌载体，不降级为 Native。

恢复还原（`dan_any.restored_carrier`）：内嵌记录为权威（id/语义/digest 取内嵌值），不写 `source_danmaku`/`source_author`/`dan_any.platform_id`；`origin_id = origin_id_v1(..., danmaku_id="restored:<record.id>", author_id="anonymous")`。重导入遇到 `dan_any="lossy"` 抛 `AdapterError::LossyReimportRejected`。原始字节整块进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal 定位。
