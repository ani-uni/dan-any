# detaolu plugin

弹幕过滤 + 相似去重插件。对单个 `DanmakuBundle` 产出过滤报告与合并视图，不修改输入。

API：`detaolu(batch, config, idp, created_at_ms) -> DetaoluOutcome`。返回的 `batch` 是展示视图（含代表记录、`MergeGroup`、`DanmakuRelation`），`report` 含过滤统计与聚类统计。

## 字段表

`proto/dan_any/v3/detaolu.proto`：

| 消息 | 字段 | 含义 |
|---|---|---|
| `DetaoluConfig` | `time_window_ms` | 聚类时间窗；只与窗内最近的簇比较（0 表示仅同位置；`time_point_tolerance_ms` 单独的零窗模式见下） |
| | `max_edit_distance` | 编辑距离合并阈值（0 禁用）；用于错别字类相似 |
| | `max_cosine` | 2-gram 余弦阈值 0..100（100 禁用）；用于重复刷屏 |
| | `trim_ending` / `trim_space` / `trim_width` | 比较前归一化：末尾标点、多余空白、全半角 |
| | `force_rules` | 比较文本归一化规则：字面规则命中后归一为规则文本；`is_regex=true` 用正则匹配并以 `Regex::replace_all` 替换 |
| | `whitelist` | 命中后不参与合并；`keep_whitelist_untouched=true` 时完全跳过 |
| | `blacklist` | 命中后直接丢弃 |
| | `cross_mode` | 为 false 时不同 placement 不合并 |
| | `keep_whitelist_untouched` | 白名单记录是否保持原样（不合并） |
| | `min_weight` / `weight_prefixes` | 可选低权重过滤阈值与参与决议的算法前缀；0 表示不启用 |
| | `non_strict` | 可选非严格模式；默认 false。开启后只改变去重作用域（按调用方分批、跨批不比对），批内聚类算法不变 |
| | `append_count_suffix` | 合并簇展示文本是否追加重数后缀（仅 `member_count > 1` 且显示计数 > 1） |
| | `count_suffix_format` | 后缀模板，默认 `{text}\u{200A}x\u{200A}{count}` |
| | `normalize_by_distinct_origins` | 为 true 时按簇内不同来源平台数归一化计数 |
| | `blacklist_sample_limit` | 每条黑名单规则保留的样本数上限，默认 5，0 表示不采样 |
| | `include_decisions` | 为 true 时在报告填充逐条 `filter_decisions`；默认 `None`/false 留空 |
| | `bucket_duration_ms` | 正数时按固定分桶 `position_ms / bucket_ms` 聚类；跨桶不合并 |
| | `time_point_tolerance_ms` | `time_window_ms=0` 且未启用固定分桶时，按排序后相邻位置差 `<= tolerance` 划分时间点组并在组内聚类 |
| | `strip_count_suffix` | 为 true 时比较前剥离已有末尾计数后缀（如 `正文 x 3`） |
| | `aggregate_likes` | 为 true 时合并簇汇总成员点赞数，并向代表记录追加 `dan_any.signal.like_count.raw` 与 `dan_any.signal.like_count` 权重信号 |
| | `inherit_gradient` | 为 true 时代表记录继承簇内首个可用文本渐变 |
| | `blocked_words_raw` | 逗号分隔的屏蔽词串：纯文本按字面、`/pattern/flags` 按正则，解析后追加到有效黑名单 |
| `DetaoluRegexRule` | `pattern` / `is_regex` / `flags` | 规则文本、是否正则与正则标志（如 `i`）；无效正则回退为大小写不敏感字面包含并记录到报告 |
| `DetaoluRuleHitStats` | `pattern` / `hit_count` / `samples` | 按有效黑名单顺序（配置项在前、`blocked_words_raw` 在后）统计命中次数与原始文本样本 |
| `DetaoluReport` | `input_count` / `kept_count` / `dropped_count` / `merged_count` | 输入、过滤保留、过滤删除、合并数 |
| | `blacklist_stats` | 每条有效黑名单规则的命中统计（未配置时为空数组） |
| | `clusters` | 每个合并簇的统计 |
| | `filter_decisions` | `include_decisions=true` 时的逐条过滤决策 |
| | `invalid_patterns` | 编译失败的无效正则/屏蔽词模式 |
| | `algorithm_id` / `algorithm_version` | `dan_any.plugin.detaolu` / `1` |
| `DetaoluClusterStats` | `member_count` / `duration_ms` / `member_ids` / `senders` | 簇大小、时间跨度、成员、发送者 |
| | `max_similarity` / `representative_text` / `similarity_reasons` | 置信度、代表文本、命中原因（identical/edit_distance/cosine_2gram） |

## 代表记录

合并簇生成一条派生记录：继承首成员的时间/样式/发送时间，文本取簇内出现次数最多者，作者为 `detaolu[bot]@dan_any`，追加 `TAG_PROTECTED`，重算 `content_digest`；`inherit_gradient=true` 且首成员无渐变时继承后续成员首个可用渐变；`aggregate_likes=true` 时汇总成员点赞数（优先 `dan_any.signal.like_count.raw`，其次原始扩展字段，再次反转 `< 1.0` 的 `dan_any.signal.like_count`）并追加 raw（精确和）与归一化 `clamp01(log2(sum+1)*0.1)` 权重信号。`MergeGroup` 记录 count/duration/senders，`RELATION_DERIVED` 指向每个成员。代表记录不写 `dan_any` 载体，删除/保留只体现在报告与原记录集合上。

## strict_deduplicate 的键口径

`strict_deduplicate` 用 `(platform, platform_id)` 作键，跨 adapter/格式生效（同一平台弹幕通过 XML/PB/JSON 多接口取到时合并）。`core/processing/import_dedupe` 用 `(adapter_id,平台,platform_id)`，只在单格式/接口内约束，二者互不替代。两处都只在传入的单个 `DanmakuBundle` 内生效；跨批次去重由宿主持久化 `core/processing` 的 `extract_dedupe_keys` / `filter_by_keys` 返回的键完成。`cross_mode=false` 时不同 placement（滚动/顶/底）不参与相似聚类，样式语义不丢。

## 非严格模式（可选）

`DetaoluConfig.non_strict=true` 时只改变**去重作用域**，不改批内聚类算法：每次调用仍对传入批做过滤与相似聚类，但不跨调用/跨批做严格键比对。在流式 ABI 中，一次 PUSH 解析出的记录构成一批；同一弹幕出现在两个 PUSH 会各保留一条，批内重复仍合并。默认 `false`：行为与未启用该字段前完全一致，不强制任何调用方迁移。样式（placement/字号/颜色/渐变）仍纳入语义，不会退化成只按文本去重。

流式处理器路径只传递 `DanmakuRecord` 帧，不携带批级的 `origins`/`weight_signals`，因此 `min_weight`/`weight_prefixes`/`aggregate_likes` 的原始来源扩展与权重信号在该路径不可用。
