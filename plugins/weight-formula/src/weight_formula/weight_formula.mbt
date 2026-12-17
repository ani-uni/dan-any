// 权重公式插件：从 OriginRecord.extensions 的 <platform>.signals 读取原始信号，
// 按 DetaoluConfig 风格的规则计算 0..1 的 WeightSignal。


const WEIGHT_FORMULA_PLUGIN_ID : String = "dan_any.plugin.weight-formula"

///| 从扩展载荷里读取 signal JSON 数值（只支持 JSON number，字符串数字不接）
fn signal_number(exts : Array[@v3.ExtensionPayload], payload_type : String, key : String) -> Double? {
  for e in exts {
    if e.payload_type == payload_type {
      let text : String = try @utf8.decode(e.data.clamped_view()) catch {
        _ => return None
      }
      let parsed : @json.Json = try @json.parse(text) catch { _ => return None }
      match parsed {
        @json.Json::Object(m) =>
          match m.get(key) {
            Some(@json.Json::Number(n, ..)) => return Some(n)
            Some(@json.Json::String(s)) => {
              let parsed : @json.Json = try @json.parse(s) catch { _ => return None }
              match parsed {
                @json.Json::Number(v, ..) => return Some(v)
                _ => ()
              }
            }
            _ => ()
          }
        _ => ()
      }
    }
  }
  None
}

///| 把信号值夹到 0..1
fn clamp01(v : Double) -> Double {
  if v < 0.0 { 0.0 } else if v > 1.0 { 1.0 } else { v }
}

///| 对单条规则求值
pub fn eval_rule(
  rule : @v3.WeightRule,
  exts : Array[@v3.ExtensionPayload],
) -> Double? {
  let platform = rule.platform
  let payload_type = platform
  let payload_type =
    if payload_type.has_suffix(".signals") || payload_type.has_suffix(".raw") {
      payload_type
    } else {
      "\{platform}.signals"
    }
  let raw = signal_number(exts, payload_type, rule.signal_key)
  let value = match raw {
    Some(v) => v
    None => return None
  }
  let result : Double = match rule.kind {
    @v3.WEIGHT_RULE_DIRECT => value * rule.scale + rule.offset
    @v3.WEIGHT_RULE_LOG2 => {
      if value <= 0.0 {
        rule.offset
      } else {
        @math.log2(value + 1.0) * rule.scale + rule.offset
      }
    }
    @v3.WEIGHT_RULE_THRESHOLD =>
      if value >= rule.threshold { rule.scale } else { rule.offset }
    @v3.WEIGHT_RULE_LINEAR => value * rule.scale + rule.offset
    _ => return None
  }
  let min = rule.min_value
  let max = rule.max_value
  let bounded = if result < min { min } else if result > max { max } else { result }
  Some(clamp01(bounded))
}

///| 公式输出：新信号 + 报告
pub(all) struct WeightFormulaOutcome {
  signals : Array[@v3.WeightSignal]
  report : @v3.WeightFormulaReport
}

///| 对整批应用公式配置，产出 WeightSignal（不修改输入）
pub fn apply_formulas(
  batch : @v3.DanmakuBundle,
  config : @v3.WeightFormulaConfig,
  computed_at_ms : UInt64?,
) -> WeightFormulaOutcome {
  let origins_by_record : Map[String, Array[@v3.ExtensionPayload]] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id {
          let list = match origins_by_record.get(link.record_id) {
            Some(v) => v
            None => []
          }
          for ext in o.extensions { list.push(ext) }
          origins_by_record[link.record_id] = list
        }
      }
    }
  }
  let signals : Array[@v3.WeightSignal] = []
  for r in batch.records {
    let exts = match origins_by_record.get(r.id) {
      Some(v) => v
      None => []
    }
    let values : Array[Double] = []
    for rule in config.rules {
      match eval_rule(rule, exts) {
        Some(v) => values.push(v * rule.weight)
        None => ()
      }
    }
    if values.length() == 0 { continue }
    let mut combined = 0.0
    match config.aggregation {
      @v3.WEIGHT_AGG_MAX =>
        for v in values { if v > combined { combined = v } }
      @v3.WEIGHT_AGG_SUM =>
        for v in values { combined += v }
      @v3.WEIGHT_AGG_WEIGHTED_AVG =>
        for v in values { combined += v }
      _ =>
        for v in values { if v > combined { combined = v } }
    }
    if config.aggregation is @v3.WEIGHT_AGG_WEIGHTED_AVG {
      combined = combined / values.length().to_double()
    }
    signals.push({
      target_record_id: r.id,
      value: clamp01(combined),
      algorithm_id: config.algorithm_id,
      algorithm_version: config.algorithm_version,
      computed_at_ms,
    })
  }
  let effective : @v3.EffectiveWeight = {
    value: 0.0,
    algorithm_id: config.algorithm_id,
    source_algorithm_ids: [],
  }
  let report : @v3.WeightFormulaReport = {
    effective: Some(effective),
    signal_count: signals.length().reinterpret_as_uint(),
    rule_count: config.rules.length().reinterpret_as_uint(),
  }
  { signals, report }
}

///| 内置平台默认公式：优先使用官方分档（DIRECT），否则用原始计数的 LOG2（scale=0.1，offset=0，范围 0..1）。
///| 只覆盖实际写入 *.signals 或 *.raw 且语义为计数/分档的平台。
pub fn default_config(platform : String) -> @v3.WeightFormulaConfig? {
  let rules : Array[@v3.WeightRule] = match platform {
    "danuni" => [
      { kind: @v3.WEIGHT_RULE_DIRECT, platform: "danuni.v2.signals", signal_key: "weight",
        scale: 0.090909, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "bili" => [
      { kind: @v3.WEIGHT_RULE_DIRECT, platform: "bili", signal_key: "weight",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "iqiyi" => [
      { kind: @v3.WEIGHT_RULE_DIRECT, platform: "iqiyi.raw", signal_key: "scoreLevel",
        scale: 0.333, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "iqiyi", signal_key: "likeCount",
        scale: 0.08, offset: 0.0, threshold: 0.0, weight: 0.5, min_value: 0.0, max_value: 1.0 },
    ]
    "maiduidui" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "maiduidui", signal_key: "likeNum",
        scale: 0.15, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "youku" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "youku", signal_key: "voteUp",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "mgtv" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "mgtv", signal_key: "v2_up_count",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "renren" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "renren", signal_key: "like_count",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "hanjutv" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "hanjutv", signal_key: "lc",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "aiyifan" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "aiyifan", signal_key: "good",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "migu" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "migu", signal_key: "praiseCount",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "sohu" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "sohu", signal_key: "fcount",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "hongguo" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "hongguo", signal_key: "digg_count",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "xigua" => [
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "xigua", signal_key: "digg_count",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    "tencent" => [
      { kind: @v3.WEIGHT_RULE_DIRECT, platform: "tencent", signal_key: "show_weight",
        scale: 0.1, offset: 0.0, threshold: 0.0, weight: 1.0, min_value: 0.0, max_value: 1.0 },
    ]
    _ => return None
  }
  Some(@v3.WeightFormulaConfig::{
    aggregation: @v3.WEIGHT_AGG_MAX,
    rules,
    algorithm_id: "dan_any.formula.default.\{platform}",
    algorithm_version: "1",
  })
}

///| 构造错误响应（其余字段用默认值）。
fn error_response(status : @v3.PluginStatus, message : String) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error: message }
}

///| 解包 protobuf 字节 → 消息（解码错误包装成 Result）。
fn[T : @lib.Read] decode_message(bytes : Bytes) -> Result[T, Error] {
  try Ok(@lib.Read::read(@lib.BytesReader::from_bytes(bytes))) catch { e => Err(e) }
}

///| 消息 → protobuf 字节（编码失败返回 None）。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///| 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(WEIGHT_FORMULA_PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "apply",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.WeightFormulaConfig",
      "dan_any.v3.WeightFormulaReport",
      true,
      false,
    ),
  ])
}

///| 统一插件入口：method="apply"，req.payload = DanmakuBundle，req.config = WeightFormulaConfig。
///| 产出信号写回 bundle.weight_signals（替换已有派生信号），报告写 resp.report。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  if req.plugin_id != WEIGHT_FORMULA_PLUGIN_ID {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  if req.method_ != "apply" {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
      "unknown method: \{req.method_}",
    )
  }
  let batch_res : Result[@v3.DanmakuBundle, Error] = decode_message(req.payload)
  let batch = match batch_res {
    Ok(v) => v
    Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "batch decode failed")
  }
  let config : @v3.WeightFormulaConfig = if req.config.length() == 0 {
    Default::default()
  } else {
    let r : Result[@v3.WeightFormulaConfig, Error] = decode_message(req.config)
    match r {
      Ok(v) => v
      Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
    }
  }
  let outcome = apply_formulas(batch, config, Some(req.created_at_ms))
  let batch_bytes = match encode_message({ ..batch, weight_signals: outcome.signals }) {
    Some(v) => v
    None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "batch encode failed")
  }
  let report_bytes = match encode_message(outcome.report) {
    Some(v) => v
    None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: batch_bytes,
    report: report_bytes,
  }
}
