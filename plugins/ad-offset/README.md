# ad-offset plugin

前置广告/片头时长补偿插件（renren 等来源）：原时间 `< ad_duration_ms` 的弹幕丢弃，其余记录时间整体前移 `ad_duration_ms`；丢弃时同步清理 origin_links、weight_signals、relations 与 merge_groups，避免孤儿引用。插件不请求平台详情、不解析 `startingLength` / `openingLength`，只消费调用方传入的 `ad_duration_ms`。

API：`apply_ad_offset(batch, platform, ad_duration_ms, should_apply) -> AdOffsetOutcome`（`should_apply` 按来源平台决定是否对某条记录生效）；`apply_ad_offset_for_platform(batch, platform, ad_duration_ms)` 默认只处理该平台的记录；`apply_timeline_transform(batch, config) -> AdOffsetOutcome` 支持倍率缩放与偏移组合。返回的 `AdOffsetOutcome` 含补偿后的 `batch` 与报告 `report`。

## 字段表

`proto/dan_any/v3/ad_offset.proto`：

| 消息 | 字段 | 含义 |
|---|---|---|
| `AdOffsetReport` | `platform` | 报告的目标平台（仅记录，不参与是否生效判定） |
| | `ad_duration_ms` | 调用方给出的前置广告时长（毫秒） |
| | `input_count` | 输入记录总数 |
| | `kept_count` | 保留并前移的记录数 |
| | `dropped_count` | 落在广告段、被丢弃的记录数 |
| | `decisions` | 逐条决策列表 |
| | `algorithm_id` / `algorithm_version` | `dan_any.plugin.ad-offset` / `1` |
| `AdOffsetDecision` | `record_id` | 记录 ID |
| | `original_position_ms` | 原位置（毫秒；无 time 视为 0） |
| | `decision` | `KEPT`=补偿后仍有效；`DROPPED`=原时间小于广告时长或变换后为负 |
| | `adjusted_position_ms` | 调整后的位置；`DROPPED` 时为空 |
| `AdOffsetConfig` | `platform` / `ad_duration_ms` / `apply_platforms` | 兼容旧参数：目标平台、前置广告时长、按来源平台过滤列表 |
| | `offset_ms` | 显式偏移；缺省回退 `-ad_duration_ms` |
| | `scale_ratio` | 位置缩放倍率（> 0 且有限）；缺省或非法时使用时长方差比例或 1.0 |
| | `source_duration_ms` / `target_duration_ms` | 时长比例缩放来源；两者均为正时生效 |

`apply_timeline_transform` 对每条匹配记录计算 `round(position_ms * scale_ratio) + offset_ms`：小于 0 丢弃并清理关联，超过 `UInt32` 上限夹取；保留记录更新 `position_ms` 并重算 `content_digest`。`apply_platforms` 非空时按列表过滤；否则 `platform` 非空时按平台匹配；否则作用于全部记录。
