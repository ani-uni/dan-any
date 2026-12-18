# transform plugin

弹幕展示变换插件：对单个 `DanmakuBundle` 做均匀采样、placement 折叠与颜色变换，不修改输入。

API：`apply_transform(batch, config) -> TransformOutcome`。返回的 `batch` 是变换后的批次，`report` 含输入/输出计数与各类变更统计。

## 字段表

`proto/dan_any/v3/transform.proto`：

| 消息 | 字段 | 含义 |
|---|---|---|
| `TransformConfig` | `max_records` | 采样上限；> 0 且输入超过上限时按位置稳定排序后均匀抽取 |
| | `fold_top_bottom_to_scroll` | 为 true 时将顶部/底部弹幕折叠为 `PLACEMENT_SCROLL_RTL` |
| | `fold_reverse_to_scroll` | 为 true 时将 `PLACEMENT_SCROLL_LTR` 折叠为 `PLACEMENT_SCROLL_RTL` |
| | `color_mode` | `COLOR_TRANSFORM_NONE` / `RESET` / `PALETTE` |
| | `reset_color_argb` | RESET 模式的目标颜色，默认 `0xFFFFFFFF` |
| | `color_pool` | PALETTE 模式的候选颜色池；缺省 alpha 时补 `0xFF` |
| | `preserve_gradient` | RESET 时是否保留已有渐变；PALETTE 时是否跳过带渐变的记录（默认 true） |
| | `only_recolor_white` | PALETTE 时是否只改白色记录（默认 true） |
| | `cycle_gradient` / `gradient_chance` / `gradient_cycle_ms` | 按时间位置在渐变停靠点间循环插值，`gradient_chance` 为触发概率（0 禁用），`gradient_cycle_ms` 为周期（0 回退 60000） |
| | `random_seed` | 确定性 xorshift64* 种子；0 与缺省回退为固定常量 |
| `TransformReport` | `input_count` / `output_count` / `sampled_dropped` | 输入数、输出数、采样丢弃数 |
| | `placement_folded` / `color_changed` | 位置折叠与颜色变更的记录数 |
| | `algorithm_id` / `algorithm_version` | `dan_any.plugin.transform` / `1` |

采样丢弃记录时同步清理 `origin_links`、`weight_signals`、`relations` 与 `merge_groups` 中的孤儿引用。修改过的记录会重算 `content_digest`。
