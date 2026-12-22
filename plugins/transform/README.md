# transform plugin

弹幕展示变换插件：对单个 `DanmakuBundle` 做均匀采样、placement 折叠、颜色变换与点赞徽章，不修改输入。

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
| | `gradient_skin` | 未显式设置 `cycle_gradient` 时按预设皮肤（`bilibili` / `sweet` / `cyber` / `sunset` / `ocean` / `mint` / `rainbow`，大小写不敏感）展开 `cycle_gradient`；`cycle_gradient` 优先 |
| | `force_recolor_platforms` | PALETTE 且 `only_recolor_white` 为 true 时，仍允许改色的来源平台列表（大小写不敏感） |
| | `like_badge` | 点赞徽章配置；启用后按记录点赞数在文本正文末尾追加徽章 |
| | `random_seed` | 确定性 xorshift64* 种子；0 与缺省回退为固定常量 |
| `LikeBadgeConfig` | `enabled` | 为 true 时附加点赞徽章 |
| | `min_display` / `hot_threshold` | 最少显示点赞数（0 回退 5）与热门阈值（0 回退 1000） |
| | `platform_hot_thresholds` | 按来源平台覆盖热门阈值（大小写不敏感） |
| | `normal_icon` / `hot_icon` / `separator` | 普通/热门图标（为空回退 `♡` / `🔥`）与分隔符（为空回退 `\u{200A}`） |
| | `compact_numbers` | 是否使用 `k` / `w` 缩写（缺省 true） |
| `TransformReport` | `input_count` / `output_count` / `sampled_dropped` | 输入数、输出数、采样丢弃数 |
| | `placement_folded` / `color_changed` | 位置折叠与颜色变更的记录数 |
| | `like_badges_applied` | 附加点赞徽章的记录数 |
| | `algorithm_id` / `algorithm_version` | `dan_any.plugin.transform` / `1` |

采样丢弃记录时同步清理 `origin_links`、`weight_signals`、`relations` 与 `merge_groups` 中的孤儿引用。修改过的记录会重算 `content_digest`。

点赞数提取优先级：`WeightSignal`（`algorithm_id == "dan_any.signal.like_count.raw"`）→ 关联 `OriginRecord.extensions` JSON 中的点赞键（`like_count` / `likeCount` / `up_count` / `v2_up_count` / `voteUp` / `digg_count` / `lc` / `up` / `like`，跨来源取最大值）→ `WeightSignal`（`algorithm_id == "dan_any.signal.like_count"`，`value > 0` 时按 `2^(value × 10) - 1` 还原）。徽章仅追加到 `DanmakuContent_Body::Text`，`RichText` / `Native` 正文保持原样。
