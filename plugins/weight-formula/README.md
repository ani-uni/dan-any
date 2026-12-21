# weight-formula plugin

权重公式插件：从 `OriginRecord.extensions` 的 `<platform>.signals`（或指定 `*.raw` 扩展）读取原始信号（支持 JSON 数值与数值字符串；单条扩展解码或解析失败时继续扫描后续匹配扩展），按配置的公式计算 0..1 的 `WeightSignal`，产出信号与报告，不修改输入。

本插件不内置全量平台表，也不依赖任何适配器包；各平台的默认权重公式与点赞计数字段由对应适配器导出（`WEIGHT_FORMULA_PLATFORM` / `weight_formula_profile`），经由 `adapters/all` 总打包表或单适配器按需依赖注入（利于 tree-shaking）。

API：
- `apply_formulas(batch, config, computed_at_ms) -> WeightFormulaOutcome`：按显式配置计算权重。
- `apply_default_formulas_with_registry` / `apply_default_formulas_with_lookup` / `apply_default_formulas`：按已注入的平台默认公式计算权重。
- `extract_like_counts_with_registry` / `extract_like_counts_with_lookup` / `extract_like_counts`：按已注入的平台点赞字段提取点赞计数，向 `weight_signals` 追加 `dan_any.signal.like_count` 信号（`clamp01(log2(count + 1) * 0.1)`）并保留已有信号。

> 说明：WASM 组合包 `@ani-uni/dan-any` 预注入了全部内置适配器的权重公式与点赞字段声明，其子路径上的 `registerWeightFormula` / `registerWeightFormulas` / `clearWeightFormulas` 为对齐签名的空操作；JS 包 `@dan-uni/dan-any` 中 `DanAnyClient` 按实例隔离已注册适配器的权重表，不共享全局可变状态。

## 字段表

`proto/dan_any/v3/weight_formula.proto`：

| 消息 | 字段 | 含义 |
|---|---|---|
| `WeightFormulaConfig` | `aggregation` | 多条规则结果的聚合：MAX / SUM / WEIGHTED_AVG |
| | `rules` | 公式规则列表 |
| | `algorithm_id` / `algorithm_version` | 产出信号的算法标识 |
| `WeightRule` | `kind` | DIRECT / LOG2 / THRESHOLD / LINEAR |
| | `platform` | 读取 `<platform>.signals` 扩展（若已带 `.signals` / `.raw` 后缀则按原样读取） |
| | `signal_key` | 扩展 JSON 内的信号键 |
| | `scale` / `offset` | 线性缩放与偏置；LOG2 用 log2(1+value)*scale+offset |
| | `threshold` | THRESHOLD 规则的判定阈值 |
| | `weight` | 该规则结果参与聚合前的乘数 |
| | `min_value` / `max_value` | 规则结果夹取范围，最终统一夹到 0..1 |
| `EffectiveWeight` | `value` | 有效权重 |
| | `algorithm_id` / `source_algorithm_ids` | 聚合算法与参与信号来源 |
| `WeightFormulaReport` | `effective` / `signal_count` / `rule_count` | 汇总信息 |
| `LikeCountEntry` | `record_id` / `like_count` / `platform` / `source_key` | 单条记录的点赞计数及来源字段 |
| `LikeCountReport` | `entries` / `matched_count` / `algorithm_id` / `algorithm_version` | 提取结果与算法标识（`dan_any.signal.like_count` / `1`） |

权重信号统一为 0..1；各平台原始计数只通过公式进入权重，不由 adapter 直接生成。

## 点赞计数字段

`extract_like_counts` 按来源平台读取（多来源取最大值，缺失或负数跳过）：

| 平台 | payload_type | key |
|---|---|---|
| bili | `bili.elem` | `like_count` |
| iqiyi | `iqiyi.signals`，回退 `iqiyi.raw` | `likeCount` |
| tencent | `tencent.signals` | `up_count` |
| youku | `youku.signals` | `voteUp` |
| mgtv | `mgtv.signals` | `v2_up_count`，回退 `up` |
| hanjutv | `hanjutv.signals` | `lc` |
| migu | `migu.signals` | `praiseCount` |
| sohu | `sohu.signals` | `fcount` |
| hongguo | `hongguo.signals` | `digg_count` |
| xigua | `xigua.signals` | `digg_count` |
| renren | `renren.signals` | `like_count` |
| aiyifan | `aiyifan.signals` | `good` |
| maiduidui | `maiduidui.signals` | `likeNum` |

## 默认公式

`default_config(platform)` 的取值原则：

1. 平台提供官方权重/打分字段 → DIRECT 线性映射到 0..1。
2. 平台没有官方权重/打分字段 → 用点赞/点踩等互动信号，经 LOG2 计算。
3. danuni 内部字段可自主设计 → weight 直接按 0..1 使用。

| 平台 | 证据 | 规则 |
|---|---|---|
| danuni | 内部 `weight`（bili 风格 0..11） | DIRECT(weight×1/11) |
| bili | 官方 `weight`（XML p8 / PB DanmakuElem.weight） | DIRECT(weight×0.1，旧 0..12 线性映射到 0..1) |
| iqiyi | 官方 `scoreLevel` 分档（`iqiyi.raw`）、`likeCount`（`iqiyi.signals` / `iqiyi.raw`） | DIRECT(scoreLevel×1/3) 与 LOG2(likeCount×0.08) 取 MAX |
| maiduidui | `likeNum` 点赞计数 | LOG2(×0.15) |
| youku / mgtv / renren / hanjutv / aiyifan / migu / sohu / hongguo / xigua | 原始点赞/计数 | LOG2(×0.1) |
| tencent | `show_weight` 官方分档（出现率低） | DIRECT(×0.1) |

其它无合适信号的平台返回 `None`，由宿主提供公式。
