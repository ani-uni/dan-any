# baha-json adapter

巴哈姆特動畫瘋（ani.gamer.com.tw）弹幕 JSON，输入为 `{"data":{"danmu":[...],"totalCount":N}}`（可选携带根级 `danuni` 升级提示）。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.baha-json` |
| platform | `baha` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `baha.json` |

Transformer：`dan_any.transformer.baha-json`（`format_string()` 同为 `baha.json`）。

detect 命中依据：字节含 `"danmu"`，且解析后根为 JSON 对象、`data.danmu` 为数组（提示性，解析仍可能失败）。集数编号不在文件里，由 `with_media_id()` 注入。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `sn`（int） | `DanmakuRecord.id`（平台稳定 ID）+ 有效 sn 时 `source_danmaku.id`；≤0/缺失则生成记录 id，不设 `source_danmaku`，且 `origin_id_v1` 的 `danmaku_id` 回退 `@identity.DigestOriginTracker` 的 `digest:<sha256>:<occ>` |
| `text` | `content.body = Text`（空文本整条跳过 + FieldLoss；超 60 字节仅 note，不截断） |
| `time`（100ms 单位） | `time.position_ms = time × 100`（整数精确；负数/溢出置空 + FieldLoss） |
| `color`（`#RRGGBB`） | `appearance.font.color_argb`；非 6 位 hex 回退 `0xFFFFFF` + FieldLoss，原串进 `baha.raw_color` |
| `size` 0/1/2 | `appearance.font.size_px` = 官方 16/24/28 px；非法回退 24px + FieldLoss，原枚举进 `baha.extra` |
| `position` 0/1/2 | `placement` = SCROLL_RTL / TOP / BOTTOM；非法置 UNSPECIFIED + FieldLoss，原值进 `baha.origin_position` |
| `userid`（string） | `author.id{domain="baha"}`；空 → `anonymous` |
| `data.totalCount` | 不进标准语义；与实际条数不符仅记 note，3001 硬上限只对非 dan-any 产物提示 |

明确不映射到标准语义的字段：无 `send_time`（v2 填导入时刻属伪造）、无 `weight/pool/attr` 概念（不发 WeightSignal、不打 tag）、根级 `danuni` 升级提示（进 `dan_any.upgrade.tip` 扩展 + note）。

## 扩展载荷字段

| payload_type | 内部键与含义 |
|---|---|
| `baha.extra` | `sn`（原值）、`userid`（原串）、`size`（原始枚举，含越界野生值） |
| `baha.origin_position` | `position` 原始值 |
| `baha.raw_color` | `color` 原始串（含畸形形态） |
| `dan_any.restored_carrier` | 标准恢复载体标记：该 `OriginRecord` 的语义由 dan_any 内嵌载体无损还原（不建立外层平台身份） |
| `dan_any.upgrade.tip` | core 归属（`platform="danuni"`）；v1/v2 升级产物提示 `{meassage,version,data}` |

## 导出与有损标记

Transformer 输出 v2 字段序：`{"danuni":{meassage,version,data},"data":{"danmu":[{sn,text,time,color,size,position,userid[,dan_any]}, ...],"totalCount":N}}`，另带根级 `dan_any` 客户端信息。`time` 转回 100ms 单位（最近舍入，半值远离零），`color` 恒 `#`+6 位大写 hex，`size`/`position`/`sn`/`userid` 优先回放扩展原值（需与当前语义一致），`totalCount` 恒为实际导出条数。格式边界：`send_time` 不进导出，SCROLL_LTR 折叠为 `position=0`，`TAG_ADVANCED`/Native 内容按文本原样发送。

导出策略统一为 `@adapter_api.ExportEmbedPolicy`（`Embed`/`Lossy`/`Pure`），按 `Native > Restored > Foreign` 优先级选主来源（`@dan_any.select_primary_origins`），由 `@dan_any.resolve_carrier_action` 决定 `danmu.dan_any`：Native 不写载体（升级产物且运行时检出有损写 `"lossy"`）；Restored/Foreign 在 `Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原），`Lossy` 写 `"lossy"`，`Pure` 省略。

恢复还原（`dan_any.restored_carrier`）：内嵌记录为权威（id/语义/digest 全取内嵌值），不写 `source_danmaku`/`source_author`/`dan_any.platform_id`；`origin_id = origin_id_v1(..., danmaku_id="restored:<record.id>", author_id="anonymous")`。Restored 来源在 Embed 模式再次导出时继续内嵌载体，不降级为 Native。重导入遇到 `dan_any="lossy"` 抛 `AdapterError::LossyReimportRejected`。原始字节整块进 `BlobAttachment`（EXACT_BYTE），记录级 Ordinal 定位。
