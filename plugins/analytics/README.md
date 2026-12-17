# analytics plugin

时间轴热力图、每日弹幕热力与弹幕内容计数：纯函数、无网络/副作用，不修改 `DanmakuBundle`。

API：

- `compute_heatmap(batch, HeatmapConfig) -> Result[HeatmapReport, String]`
- `find_peak(points) -> HeatmapPoint?`
- `compute_content_stats(batch, ContentStatsConfig) -> Result[ContentStatsReport, String]`
- `compute_field_stats(batch, FieldStatsConfig) -> Result[FieldStatsReport, String]`
- `compute_daily_heatmap(batch, DailyHeatmapConfig) -> Result[DailyHeatmapReport, String]`

## 统一输入过滤

`StatsFilter` 对所有统计方法与流式累加器生效：位置毫秒闭区间、发送墙钟秒闭区间、
`Placement` 集合（空=不过滤，含 UNSPECIFIED 为非法配置）。缺字段的记录在对应范围
未指定时通过、指定时被排除。各 Config 的 `filter` 字段为可空 proto message，空等价
于空过滤；非法配置返回 `INVALID_FILTER`。报告的 `filtered_out_count` 为被排除条数，
`input_count` 是过滤前记录数。

## 热力图

按 `granularity_ms` 把时间轴切成固定桶，统计每条记录 `data.time.position_ms` 落入的桶。

| 配置字段 | 缺省 | 含义 |
|---|---|---|
| `granularity_ms` | 1000 | 桶宽（毫秒）；显式 0 = 自动：`ceil(video_duration_ms / target_buckets)` |
| `video_duration_ms` | 有效 position 的最大值 | 时间轴上界；显式 0 返回 `INVALID_VIDEO_DURATION`；小于某条 position 时该条跳过 |
| `max_buckets` | 1000000 | 桶数上限；超过返回 `TOO_MANY_BUCKETS` |
| `target_buckets` | 400 | 自动粒度的目标桶数（仅 `granularity_ms=0` 时生效） |

桶数固定为 `floor(video_duration_ms / granularity_ms) + 1`，因此时长整除粒度时末尾会多一个空桶。空批次返回空 `points`；只有 `position_ms=0` 的记录时返回 1 个桶。`data` 或 `data.time` 缺失的记录跳过并计入 `skipped_missing_time_count`。

| 报告字段 | 含义 |
|---|---|
| `points` | 每桶的 `time_ms`（桶起始时间）与 `count` |
| `input_count` | 输入记录数 |
| `counted_count` | 成功计入桶的记录数 |
| `skipped_missing_time_count` | 缺 `data` 或 `time` 的记录数 |
| `skipped_out_of_range_count` | position 超过 `video_duration_ms` 的记录数 |
| `granularity_ms` / `video_duration_ms` | 实际使用的参数 |
| `algorithm_id` / `algorithm_version` | `dan_any.plugin.analytics.heatmap` / `1` |

`find_peak` 返回 `count` 最大的桶；并列时取最早的桶，空数组返回 `None`。

## 内容计数

只统计 `DanmakuContent_Body::Text`，按原串精确匹配（不 trim、不折叠大小写）。`RichText` / `Native` / `NotSet` 跳过并计入 `skipped_non_text_count`；空串跳过并计入 `skipped_empty_count`；缺失 `data` 或 `content` 计入 `skipped_missing_content_count`。内容统计不依赖时间字段。

| 配置字段 | 缺省 | 含义 |
|---|---|---|
| `top_n` | 10 | 最多返回多少条；显式 0 返回 `INVALID_TOP_N` |
| `min_count` | 1 | 只返回出现次数不少于该值的内容；显式 0 返回 `INVALID_MIN_COUNT` |

结果按出现次数降序；并列时按该内容在批次中的首次出现顺序。

| 报告字段 | 含义 |
|---|---|
| `items` | `text` 与 `count`，最多 `top_n` 条 |
| `input_count` | 输入记录数 |
| `counted_count` | 参与统计的非空纯文本记录数 |
| `skipped_missing_content_count` | 缺 `data` 或 `content` 的记录数 |
| `skipped_non_text_count` | 非纯文本记录数 |
| `skipped_empty_count` | 空串记录数 |
| `distinct_content_count` | 过滤前的不同内容数 |
| `top_n` / `min_count` | 实际使用的参数 |
| `algorithm_id` / `algorithm_version` | `dan_any.plugin.analytics.content-stats` / `1` |

## 字段分布

统计位置、颜色、字号、标签、作者与来源平台，每组独立按 `top_n` 截断、按 `min_count` 过滤；并列时按该值在批次中的首次出现顺序。平台取记录首个关联来源的 `OriginRecord.platform`，无来源或平台为空计入缺失。

| 配置字段 | 缺省 | 含义 |
|---|---|---|
| `top_n` | 10 | 每组最多返回多少条；显式 0 返回 `INVALID_TOP_N` |
| `min_count` | 1 | 每组只返回出现次数不少于该值的项；显式 0 返回 `INVALID_MIN_COUNT` |

| 报告字段 | 含义 |
|---|---|
| `placements` / `colors` / `font_sizes` / `tags` / `authors` / `platforms` | 各组分布（`count` 降序，最多 `top_n` 条） |
| `input_count` | 输入记录数 |
| `missing_appearance_count` | 缺 `appearance` 的记录数 |
| `missing_color_count` / `missing_size_count` | 缺 `color_argb` / `size_px` 的记录数 |
| `untagged_record_count` | 无 `classification` 或 tags 为空的记录数 |
| `missing_author_count` | 缺 `author.id` 的记录数 |
| `missing_platform_count` | 无来源平台归属的记录数 |
| `distinct_*_count` | 过滤/截断前的各组不同值数量 |
| `top_n` / `min_count` | 实际使用的参数 |
| `algorithm_id` / `algorithm_version` | `dan_any.plugin.analytics.field-stats` / `1` |

## 每日弹幕热力

按 `Danmaku.send_time`（发送墙钟）归入本地日历日，输出 GitHub 贡献格子图所需的密集
`days[]`：统计范围内每天一条（含 `count=0`），不设条数上限。播放位置 `position_ms`
不参与归日；`send_time` 缺失的记录不参与统计，计入 `skipped_no_send_time_count`。

| 配置字段 | 缺省 | 含义 |
|---|---|---|
| `start_date` / `end_date` | 有效记录的最小/最大本地日期 | `YYYY-MM-DD` 闭区间；非法返回 `INVALID_DATE`，起止倒置返回 `INVALID_DATE_RANGE` |
| `filter` | 空 | `StatsFilter`，见「统一输入过滤」 |

| 报告字段 | 含义 |
|---|---|
| `days` | 每天一条 `date` + `count`（含零、无上限） |
| `input_count` / `filtered_out_count` | 过滤前记录数 / 被过滤排除条数 |
| `counted_count` | 成功归日且落在显式日期范围内的记录数 |
| `skipped_no_send_time_count` / `skipped_invalid_send_time_count` / `skipped_out_of_range_date_count` | 缺发送时间 / 时间戳无法解析 / 归日后超出显式范围 |
| `timezone_id` / `start_date` / `end_date` | 实际使用的时区标识与实际日期范围 |
| `algorithm_id` / `algorithm_version` | `dan_any.plugin.analytics.daily-heatmap` / `1` |

日界时区由宿主注入的 env 决定，优先级：`TZIF_BYTES`（+`TZIF_ID`）→ `TZ_OFFSET_SECONDS`
（+`TZ` 作为标识）→ 宿主本地时区（native/JS）→ UTC。固定偏移不反映历史夏令时；
需要精确本地日历日请提供 TZif 字节。JS/WASM 客户端构造时自动注入 `TZ` 与
`TZ_OFFSET_SECONDS`，调用方也可 `setEnv` 覆盖。插件 method 名 `daily_heatmap`。
