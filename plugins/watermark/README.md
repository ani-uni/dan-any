# watermark plugin

弹幕防泄露/溯源水印插件（独立可选）：对 `DanmakuBundle` 注入可见 + 零宽签名水印、校验水印并剥离零宽字符，并与 dan-any Provenance 深度联动；不修改输入批次。

## API

- `inject_watermarks(batch, config) -> WatermarkInjectOutcome`
- `verify_watermarks(batch, config) -> WatermarkVerifyReport`
- `verify_watermarks_with_bundle(batch, config) -> (DanmakuBundle?, WatermarkVerifyReport)`
- `strip_watermarks(batch) -> WatermarkStripOutcome`

`run_plugin` 支持 `inject` / `verify` / `strip` 三个 method；报告与算法标识为 `algorithm_id = dan_any.plugin.watermark`、`algorithm_version = 1`。`verify` 在 `attach_verified_provenance = Some(true)` 且存在有效水印时通过 `output_bundle` 返回带回写验真 Provenance 的批次。

## 常量

| 常量 | 值 | 用途 |
|---|---|---|
| `WATERMARK_EXT_TRACE` | `dan_any.watermark.trace` | 注入时写入的溯源签名扩展类型 |
| `WATERMARK_EXT_VERIFIED` | `dan_any.watermark.verified` | 验真回写的签名扩展类型 |
| `WATERMARK_META_PLATFORM` | `dan_any` | 水印 OriginMeta 平台 |
| `WATERMARK_META_FORMAT` | `watermark.v1` | 水印 OriginMeta 格式 |

## 字段表

`proto/dan_any/v3/watermark.proto`：

| 消息 | 字段 | 含义 |
|---|---|---|
| `WatermarkInjectConfig` | `text` | 可见水印文本；去除零宽/控制字符并 trim，少于 2 码点不注入，超过 60 码点截断 |
| | `secret` | HMAC 密钥；为空时仅注入可见水印（`has_signature = false`） |
| | `resource_key` | 资源标识，参与签名载荷；非空时原样使用 |
| | `interval_sec` | 间隔秒；0 回退 300，夹到 `[30, 1800]` |
| | `first_sec` | 首个水印目标秒；0 回退 5 |
| | `max_watermarks` | 最大水印数；0 回退 200 |
| | `timestamp_ms` / `nonce` / `random_seed` | 可选的确定性时间戳、16 位 nonce 与随机种子 |
| | `derive_resource_from_origin` | 默认 true，`resource_key` 为空时按记录上游 Origin 派生规范资源键 |
| | `record_provenance` | 默认 true，写入 watermark OriginMeta/OriginRecord/OriginLink 与 PreservationReport 标注 |
| `WatermarkInjectReport` | `input_count` / `injected_count` | 输入记录数与注入记录数 |
| | `has_signature` | 是否生成签名载荷（secret 非空） |
| | `provenance_origins_added` | 新增 watermark OriginRecord 数 |
| `WatermarkVerifyConfig` | `secret` / `expected_resource_key` | 校验密钥与可选期望资源；期望为空时按上游 Origin 自动派生资源键复验 |
| | `attach_verified_provenance` | 为 true 时回写 `dan_any.watermark.verified` Provenance 到输出 bundle |
| `WatermarkMatch` | `record_id` / `deployment_tag` / `resource_hash` | 记录 ID、部署标签、资源哈希 |
| | `resource_matched` / `timestamp_minutes` | 资源是否匹配（未指定期望且无上游时为 None）、水印时间戳分钟数 |
| | `origin_ids` / `source_platforms` / `source_media_ids` / `source_danmaku_ids` | 记录上游来源信息（去重，排除水印自身来源） |
| | `has_watermark_provenance` / `provenance_consistent` | 是否关联到 `dan_any.watermark.trace` 扩展、隐写载荷与 Provenance 是否一致 |
| `WatermarkVerifyReport` | `scanned_count` / `valid_count` / `invalid_signature_count` | 扫描 Text 记录数、有效数、签名无效数 |
| | `matches` / `provenance_matched_count` / `provenance_mismatch_count` | 有效匹配列表、Provenance 一致/不一致计数 |
| `WatermarkStripReport` | `input_count` / `stripped_count` | 输入记录数与发生变化的记录数 |

## 计算规则

- `inject`：只处理非空 `Text` 记录，按 `(position_ms, index)` 排序；每个目标时间（含首个 `first_sec`）优先选择首个 `position_ms >= target` 的未用候选，仅首个目标在全集均早于 `first_sec` 时才兜底首条未用候选。可见文本经零宽混淆，前缀/后缀由 xorshift32 选择；写入后的记录重算 `content_digest`。每条注入记录按自身有效 `resource_key` 生成签名载荷。
- `inject` 溯源：默认按 `resource_key` 显式值或上游 Origin（`<platform>:<media_id>` → `<platform>` → 首个 `origin_id` → `unknown`）派生资源键；注入后追加一条 `OriginMeta`（byte 部分保真、语义精确），为每条注入记录追加带 `dan_any.watermark.trace` 扩展的 `OriginRecord` 并挂到 `OriginLink`，同时在 `PreservationReport` 标注 `content.text / watermark_injected`。
- `verify`：扫描全部 `Text` 记录，使用 `@wm.decode_watermark` 提取有效匹配；签名不一致计入 `invalid_signature_count`。关联记录上游来源，若 `expected_resource_key` 未指定则按上游派生键自动复验；比对 `dan_any.watermark.trace` 中的 `deployment_tag`、`resource_hash`、`timestamp_minutes` 与隐写载荷一致性，分别计入 `provenance_matched_count` / `provenance_mismatch_count`。
- `strip`：对 `Text` 与 `RichText` 文本块剥离零宽水印字符（保留可见文字），仅对发生变化的记录重算 `content_digest`；`Native` 原样保留。
