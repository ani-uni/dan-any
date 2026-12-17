# weight-formula plugin

权重公式插件：从 `OriginRecord.extensions` 的 `<platform>.signals` 读取原始信号，按配置的公式计算 0..1 的 `WeightSignal`，产出信号与报告，不修改输入。

API：`apply_formulas(batch, config, computed_at_ms) -> WeightFormulaOutcome`。返回的 `signals` 追加到 `DanmakuBundle.weight_signals` 后由后续聚合/过滤消费。

## 字段表

`proto/dan_any/v3/weight_formula.proto`：

| 消息 | 字段 | 含义 |
|---|---|---|
| `WeightFormulaConfig` | `aggregation` | 多条规则结果的聚合：MAX / SUM / WEIGHTED_AVG |
| | `rules` | 公式规则列表 |
| | `algorithm_id` / `algorithm_version` | 产出信号的算法标识 |
| `WeightRule` | `kind` | DIRECT / LOG2 / THRESHOLD / LINEAR |
| | `platform` | 读取 `<platform>.signals` 扩展 |
| | `signal_key` | 扩展 JSON 内的信号键 |
| | `scale` / `offset` | 线性缩放与偏置；LOG2 用 log2(1+value)*scale+offset |
| | `threshold` | THRESHOLD 规则的判定阈值 |
| | `weight` | 该规则结果参与聚合前的乘数 |
| | `min_value` / `max_value` | 规则结果夹取范围，最终统一夹到 0..1 |
| `EffectiveWeight` | `value` | 有效权重 |
| | `algorithm_id` / `source_algorithm_ids` | 聚合算法与参与信号来源 |
| `WeightFormulaReport` | `effective` / `signal_count` / `rule_count` | 汇总信息 |

权重信号统一为 0..1；各平台原始计数只通过公式进入权重，不由 adapter 直接生成。

## 默认公式

`default_config(platform)` 的取值原则：

1. 平台提供官方权重/打分字段 → DIRECT 线性映射到 0..1。
2. 平台没有官方权重/打分字段 → 用点赞/点踩等互动信号，经 LOG2 计算。
3. danuni 内部字段可自主设计 → weight 直接按 0..1 使用。

| 平台 | 证据 | 规则 |
|---|---|---|
| danuni | 内部 `weight`（bili 风格 0..11） | DIRECT(weight×1/11) |
| bili | 官方 `weight`（XML p8 / PB DanmakuElem.weight） | DIRECT(weight×0.1，旧 0..12 线性映射到 0..1) |
| iqiyi | 官方 `scoreLevel` 分档、`likeCount` | DIRECT(scoreLevel×1/3) 与 LOG2(likeCount×0.08) 取 MAX |
| maiduidui | `likeNum` 点赞计数 | LOG2(×0.15) |
| youku / mgtv / renren / hanjutv / aiyifan / migu / sohu / hongguo / xigua | 原始点赞/计数 | LOG2(×0.1) |
| tencent | `show_weight` 官方分档（出现率低） | DIRECT(×0.1) |

其它无合适信号的平台返回 `None`，由宿主提供公式。
