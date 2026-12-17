# curation plugin

跨来源 ID 匹配与时间轴对齐建议插件：纯函数、无网络/副作用，只产出 `CurationReport`（哪些记录视为同一条、每条建议偏移多少），不修改 `DanmakuBundle`、不做批次合并、过滤或去重。后者属于另外的插件。

API：`curate(CurationInput) -> CurationReport`。

## 字段表

输入 `proto/dan_any/v3/curation.proto`：

| 消息 | 字段 | 含义 |
|---|---|---|
| `CurationInput` | `records` | 多个来源的记录引用列表（`CurationSourceRef`） |
| | `match_config` | 匹配规则配置；缺省为 enabled、容差 0、仅精确匹配 |
| | `alignments` | 时间轴对齐规则列表（按来源批次可选生效） |
| `CurationSourceRef` | `batch_id` | 调用方给的批次标识；同批次内不产生跨来源匹配 |
| | `record_id` | `DanmakuRecord.id` |
| | `origin_id` / `platform` / `format` | 关联来源记录身份与格式 |
| | `source_danmaku_id` / `source_author_id` / `media_id` | 源侧弹幕/作者/媒体 ID，用于精确匹配 |
| | `position_ms` / `duration_ms` | 当前位置与可选时长（缩放用） |
| | `content_digest` / `content_text` | 内容摘要与文本（弱证据匹配用） |
| `CrossSourceMatchConfig` | `enabled` | 是否做跨来源匹配 |
| | `time_tolerance_ms` | digest/文本匹配的时间容差（0=只接受完全相同） |
| | `allow_digest_match` / `allow_text_match` | 是否启用摘要/文本+时间匹配 |
| `TimelineAlignment` | `batch_id` | 作用来源（空=全部） |
| | `offset_ms` | 正数延后、负数提前 |
| | `scale` | true=按 `(duration + offset_ms) / duration` 缩放 |
| | `position_min_ms` / `position_max_ms` | 仅对齐该时间段的记录（可空） |

输出：

| 消息 | 字段 | 含义 |
|---|---|---|
| `CurationReport` | `matches` | 跨来源匹配结果列表 |
| | `adjustments` | 时间轴调整建议列表 |
| | `input_record_count` | 输入记录数 |
| | `matched_group_count` | 匹配结果条数 |
| | `algorithm_id` / `algorithm_version` | `dan_any.curation` / `1` |
| `CrossSourceMatch` | `left_batch_id` / `left_record_id` | 来源 A 的批次与记录 |
| | `right_batch_id` / `right_record_id` | 来源 B 的批次与记录 |
| | `kind` | 匹配类型（精确来源 > 媒体+弹幕 ID > 摘要+时间 > 文本+时间） |
| | `confidence` | 置信度：1.0 / 0.95 / 0.85 / 0.6 |
| `TimelineAdjustment` | `batch_id` / `record_id` | 被建议调整的来源与记录 |
| | `original_position_ms` / `adjusted_position_ms` | 原位置与建议新位置（UInt32 饱和） |
| | `rule_id` | 命中的规则标识 |

`v3` 指上述类型所在的 `dan_any.v3` 命名空间；本插件不解析标题/平台配置字符串，单批次去重与过滤不属于本插件。
