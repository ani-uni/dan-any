# ad-offset plugin

前置广告/片头时长补偿插件（renren 等来源）：原时间 `< ad_duration_ms` 的弹幕丢弃，其余记录时间整体前移 `ad_duration_ms`；丢弃时同步清理 origin_links、weight_signals、relations 与 merge_groups，避免孤儿引用。插件不请求平台详情、不解析 `startingLength` / `openingLength`，只消费调用方传入的 `ad_duration_ms`。

API：`apply_ad_offset(batch, platform, ad_duration_ms, should_apply) -> AdOffsetOutcome`（`should_apply` 按来源平台决定是否对某条记录生效）；`apply_ad_offset_for_platform(batch, platform, ad_duration_ms)` 默认只处理该平台的记录。返回的 `AdOffsetOutcome` 含补偿后的 `batch` 与报告 `report`。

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
| | `decision` | `KEPT`=补偿后仍有效；`DROPPED`=原时间小于广告时长 |
| | `adjusted_position_ms` | 前移后的位置；`DROPPED` 时为空 |
