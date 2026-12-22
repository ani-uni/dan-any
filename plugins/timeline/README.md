# timeline plugin

通用时间轴变换插件：对单个 `DanmakuBundle` 做偏移、倍率缩放、区间裁剪、分段拼接与负值策略，不修改输入批次。丢弃记录时同步清理 `origin_links`、`weight_signals`、`relations` 与 `merge_groups` 中的孤儿引用；位置变化的记录重算 `content_digest`。

API：`apply_timeline(batch, config) -> Result[TimelineOutcome, String]`。返回的 `TimelineOutcome` 含变换后的 `batch` 与报告 `report`；区间配置起点大于终点时返回 `INVALID_TIMELINE_CONFIG`。`run_plugin` 以 `method="apply"` 消费 `DanmakuBundle` 与 `TimelineConfig`，产出 `DanmakuBundle` 与 `TimelineReport`。

## 字段表

`proto/dan_any/v3/timeline.proto`：

| 消息 | 字段 | 含义 |
|---|---|---|
| `TimelineConfig` | `apply_platforms` | 非空时只变换来源平台在列表中的记录，其余记录原样保留 |
| | `offset_ms` | 有符号偏移（毫秒），默认 0 |
| | `scale_ratio` | 显式缩放倍率（有限正数）；缺省或非法时回退时长比例，再回退 1.0 |
| | `source_duration_ms` / `target_duration_ms` | 时长比例来源；两者均为正时倍率为 `target / source` |
| | `clip_start_ms` / `clip_end_ms` | 全局模式的闭区间裁剪 `[start, end]`，区间外记录丢弃 |
| | `negative_policy` | `TIMELINE_NEGATIVE_DROP` 丢弃负位置；`TIMELINE_NEGATIVE_CLAMP_ZERO` 夹到 0 |
| | `segments` | 非空时进入分段模式；匹配第一个满足区间的分段，未匹配记录丢弃 |
| | `include_decisions` | 为 true 时填充 `report.decisions`；默认 false 以避免报告膨胀 |
| `TimelineSegment` | `clip_start_ms` / `clip_end_ms` | 分段闭区间起点与可选终点 |
| | `offset_ms` | 该段的有符号偏移 |
| | `scale_ratio` | 该段的缩放倍率（有限正数），缺省或非法时按 1.0 |
| `TimelineDecision` | `record_id` / `original_position_ms` | 记录 ID 与原始位置 |
| | `decision` | `KEPT` / `DROPPED` / `CLAMPED` |
| | `adjusted_position_ms` | 调整后位置；`DROPPED` 时为空 |
| `TimelineReport` | `input_count` | 输入记录总数 |
| | `kept_count` / `dropped_count` | 参与变换的记录中保留数与丢弃数（不含平台过滤跳过的记录） |
| | `clamped_count` | 因负值策略夹到 0 或超过 `UInt32` 上限被夹取的记录数 |
| | `decisions` | 参与变换记录的逐条决策，仅在 `include_decisions` 为 true 时填充 |
| | `algorithm_id` / `algorithm_version` | `dan_any.plugin.timeline` / `1` |

## 计算规则

全局模式（`segments` 为空）：先按可选的 `[clip_start_ms, clip_end_ms]` 丢弃窗外记录，再计算 `round(position_ms * scale_ratio) + offset_ms`。分段模式：取第一个 `clip_start_ms <= position_ms <= clip_end_ms` 的分段，计算 `round((position_ms - clip_start_ms) * segment.scale_ratio) + segment.offset_ms`，未命中任何分段则丢弃。

负值按 `negative_policy` 处理；超过 `UInt32` 上限统一夹到 `4294967295`。平台过滤不命中的记录不参与裁剪、分段或变换。
