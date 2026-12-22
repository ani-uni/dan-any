# curation plugin

跨来源 ID 匹配、自动时间轴对齐与批次级 curation 插件：纯函数、无网络/副作用。`curate` 只产出 `CurationReport`（哪些记录视为同一条、每条建议偏移多少）；`auto_align` 与 `curate_batches` 可对多个 `DanmakuBundle` 估计偏移，并在 `apply_alignment` 开启时输出平移后的批次字节（不修改原始输入）。

API：
- `curate(CurationInput) -> CurationReport`
- `auto_align(CurationBatchesInput) -> Result<CurationBatchesReport, String>`
- `curate_batches(CurationBatchesInput) -> Result<CurationBatchesReport, String>`

插件方法（`plugin_manifest` / `run_plugin`）：

| method | 输入类型 | 配置类型 | 报告类型 | returns_bundle | resumable |
|---|---|---|---|---|---|
| `curate` | `dan_any.v3.CurationInput` | `""` | `dan_any.v3.CurationReport` | false | false |
| `auto_align` | `dan_any.v3.CurationBatchesInput` | `""` | `dan_any.v3.CurationBatchesReport` | false | false |
| `curate_batches` | `dan_any.v3.CurationBatchesInput` | `""` | `dan_any.v3.CurationBatchesReport` | false | false |

`auto_align`：解码 `bundles`，以 `reference_batch_index` 指向的批次为基准，使用 `dan-ops` 的文本对齐摘要估计其余批次偏移（`estimated_offset_ms = target - reference`）。当 `apply_alignment=true` 且估计达到匹配率/有效占比/共识占比与 `offset_threshold_ms` 门槛时，按 `-estimated_offset_ms` 平移该批次所有记录（UInt32 饱和到 `0..4294967295`），用语义摘要重算 `content_digest`，写入 `aligned_bundles`；否则保留原始批次字节。基准批次偏移恒为 0、`applied=false`。空 `bundles` 返回空报告；参考索引越界或字节解码失败返回 `Err`。

`curate_batches`：若配置了 `auto_align` 先执行上述对齐；随后把对齐后（已应用）或原始批次展平为 `CurationSourceRef[]`（记录字段 + `origin_links`/`origins`/`origin_metas` 提供的来源信息），并在 `match_config.enabled=true` 时调用 `curate`，把结果写入 `curation_report`。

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
| `CurationBatchesInput` | `bundles` | 各批次 `DanmakuBundle` 的 proto 字节 |
| | `batch_ids` | 各批次标识；缺失或为空时回退 `batch-{i}` |
| | `auto_align` | 可选自动对齐配置 |
| | `match_config` | 可选跨来源匹配配置（仅 `curate_batches` 使用） |
| `AutoAlignConfig` | `reference_batch_index` | 参考批次下标（0 基） |
| | `min_match_ratio` / `min_effective_ratio` / `min_consensus_ratio` | 匹配率/有效占比/共识占比下限；缺省 0.8 / 0.05 / 0.15 |
| | `offset_threshold_ms` / `bucket_ms` | 偏移生效阈值（缺省 1000）与投票桶宽（缺省 1000） |
| | `apply_alignment` | true=达到门槛时真正平移记录并重算摘要 |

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
| `CurationBatchesReport` | `estimates` | 各批次自动对齐估计（与输入批次一一对应） |
| | `aligned_bundles` | 各批次对齐后的字节（未应用时保留原始字节） |
| | `curation_report` | `curate_batches` 且匹配配置启用时的跨来源报告 |
| | `algorithm_id` / `algorithm_version` | `dan_any.curation` / `1` |
| `AutoAlignEstimate` | `batch_index` / `batch_id` | 批次下标与标识 |
| | `estimated_offset_ms` | 估计偏移（毫秒，`target - reference`） |
| | `votes` / `match_count` | 最佳桶票数 / 文本匹配条数 |
| | `match_ratio` / `effective_ratio` / `consensus_ratio` | 匹配率 / 有效占比 / 共识占比 |
| | `applied` | 是否按该偏移实际平移了记录 |

`v3` 指上述类型所在的 `dan_any.v3` 命名空间；本插件不解析标题/平台配置字符串，单批次去重与过滤不属于本插件。
