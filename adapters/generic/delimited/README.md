# generic-delimited adapter / transformer

通用分隔文本弹幕：每行 `<时间><分隔符><文本>`，支持 Tab、`|`、`,` 三种分隔符，与 v3 `DanmakuBundle` 双向转换。

## 元信息

| 字段 | Adapter | Transformer |
|---|---|---|
| id | `dan_any.adapter.generic-delimited` | `dan_any.transformer.generic-delimited` |
| platform | `generic` | `generic` |
| carrier | `delimited` | `delimited` |
| format_version | `None` | `None` |
| source | `None` | `None` |
| format_string | `generic.delimited` | `generic.delimited` |

`detect()` 为保守检测：拒绝空输入、含 NUL 或常见二进制魔数（gzip/zstd/ZIP）的输入、UTF-8 解码失败输入，以及首个非空白字符为 `{`、`[`、`<` 的输入（避免把 JSON/XML/ASS 误判为分隔文本）。随后扫描至多前 50 条非空非注释行，要求至少一条有效行且有效行占比不低于 60%（有效行 = 可解析时间 + 分隔符 + 非空文本）。

## 导入

- UTF-8 解码，移除可选 UTF-8 BOM；按 `\n` 分行，跳过空行和 `#` 开头的注释行（行首尾空白去掉）。
- 分隔符按优先级选择：Tab > `|` > `,`；只切第一个分隔符，剩余部分为文本（文本可继续包含分隔符）。
- 时间格式：十进制秒（`12.5` / `0` / `125.125`）或 `[H:]MM:SS[.mmm]`，秒与毫秒之间兼容 `.` 与 `,`（如 `00:01:02,500`）。负数、越界、分/秒超过 59、格式畸形均跳过并记 `FieldLoss`。
- 文本去首尾空白；为空时跳过并记 `FieldLoss`。缺少分隔符的行同样跳过并记 `FieldLoss`。
- 非空输入若没有任何有效行，抛出 `AdapterError::MalformedInput`。

| 源字段 | v3 目标 |
|---|---|
| 行时间 | `Danmaku.time.position_ms`（`duration_ms=None`） |
| 文本 | `Danmaku.content.body.Text`（去首尾空白） |
| 位置（无字段） | `appearance.placement = PLACEMENT_SCROLL_RTL` |
| 字号/透明度/粗体/渐变（无字段） | `size_px=None`、`opacity=None`、`bold=None`、`gradient=None` |
| 颜色（无字段） | `appearance.font.color_argb = 0xFFFFFFFF` |
| 作者/分类/发送时间（无字段） | `author=None`、`classification=None`、`send_time=None` |
| 行号（0-based） | `OriginLink.locator = RecordLocator.Ordinal(line_index)` |
| 输入字节整体 | `DanmakuBundle.attachments`（`sha256` + 原始 `data`） |

来源记录：`OriginRecord.platform="generic"`、`format="generic.delimited"`、`adapter_id`/`adapter_version` 为适配器标识与版本；`source_media` 仅在配置 `media_id` 非空时写入；`fidelity.byte_fidelity=EXACT_BYTE`，`semantic_fidelity` 在无跳过行时为 `EXACT_SEMANTIC`，存在 `FieldLoss` 时为 `PARTIAL`。每条记录均通过 `@validation.validate_record`，`content_digest` 由 `@digest.semantic_digest` 计算。格式不携带的字段在 `PreservationReport` 中以 note 注明。

## 导出

`DelimitedTransformer` 遍历记录并逐条输出：

```text
<秒>,<文本>\n
```

- 秒取 `time.position_ms` 的最短十进制形态（`12500 → 12.5`、`65000 → 65`、`65012 → 65.012`）；缺失时间按 `0` 处理。
- 仅导出 `content.body.Text` 记录；文本中的 `\r`、`\n` 替换为空格，空白文本记录跳过。
- 输出固定使用 `,` 分隔；文本中的逗号保留在文本字段（导入按首个分隔符切分）。
- `DelimitedExportSession::new(transformer, batch)` + `step(budget)` 支持分片导出，结果与 `export_bytes` 逐字节一致。

## 配置

通过 `DanmakuAdapter::import_bytes_with_config` 传入 `dan_any.v3.AdapterImportOptions`（protobuf 二进制），仅接受 `media_id` 字段：

| 字段 | 类型 | 默认 | 说明 |
|---|---|---|---|
| `media_id` | `optional string` | 未设置 | 写入 `OriginRecord.source_media={platform:"generic", media_id}` 并参与 `origin_id_v1`；可用 `DelimitedAdapter::with_media_id` 等价构造 |

其它字段（`wal` / `row_offset` / `row_limit` / `default_domain` / `validate` / `instance_id`）会被拒绝并抛出 `AdapterError::UnsupportedFeature`。
