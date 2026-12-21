// 本适配器的默认权重公式与点赞计数字段声明：供 adapters/all 汇总或按需注入 weight-formula 插件。

///|
pub const WEIGHT_FORMULA_PLATFORM : String = "mgtv"

///|
pub fn weight_formula_profile() -> @adapter_api.WeightFormulaProfile {
  {
    platform: WEIGHT_FORMULA_PLATFORM,
    default_formula: Some(
      @adapter_api.default_weight_formula_config(WEIGHT_FORMULA_PLATFORM, [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "mgtv", signal_key: "v2_up_count",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
      ]),
    ),
    like_count_specs: [("mgtv.signals", "v2_up_count"), ("mgtv.signals", "up")],
  }
}
