// 权重公式插件：从 OriginRecord.extensions 的 <platform>.signals 读取原始信号，
// 按 DetaoluConfig 风格的规则计算 0..1 的 WeightSignal。


const WEIGHT_FORMULA_PLUGIN_ID : String = "dan_any.plugin.weight-formula"

pub const LIKE_COUNT_ALGO_ID : String = "dan_any.signal.like_count"

const LIKE_COUNT_ALGO_VERSION : String = "1"

///| 从扩展载荷里读取 signal JSON 数值（支持 JSON number 及数值字符串）
fn signal_number(exts : Array[@v3.ExtensionPayload], payload_type : String, key : String) -> Double? {
  for e in exts {
    if e.payload_type == payload_type {
      let text : String = try @utf8.decode(e.data.clamped_view()) catch {
        _ => continue
      }
      let parsed : @json.Json = try @json.parse(text) catch { _ => continue }
      match parsed {
        @json.Json::Object(m) =>
          match m.get(key) {
            Some(@json.Json::Number(n, ..)) => return Some(n)
            Some(@json.Json::String(s)) => {
              let parsed : @json.Json = try @json.parse(s) catch { _ => continue }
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

///| 构建 origin_id → OriginRecord 索引，避免按记录查找时退化为 O(N^2)。
fn index_origins(batch : @v3.DanmakuBundle) -> Map[String, @v3.OriginRecord] {
  let by_id : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins {
    by_id[o.id] = o
  }
  by_id
}

///| 对整批应用公式配置，产出 WeightSignal（不修改输入）
pub fn apply_formulas(
  batch : @v3.DanmakuBundle,
  config : @v3.WeightFormulaConfig,
  computed_at_ms : UInt64?,
) -> WeightFormulaOutcome {
  let origin_by_id = index_origins(batch)
  let origins_by_record : Map[String, Array[@v3.ExtensionPayload]] = Map([])
  for link in batch.origin_links {
    let list = match origins_by_record.get(link.record_id) {
      Some(v) => v
      None => {
        let fresh : Array[@v3.ExtensionPayload] = []
        origins_by_record[link.record_id] = fresh
        fresh
      }
    }
    for att in link.origins {
      match origin_by_id.get(att.origin_id) {
        Some(o) =>
          for ext in o.extensions {
            list.push(ext)
          }
        None => ()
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

///| 按每条记录关联的 origin.platform 自动套用内置默认公式（多来源按 MAX 聚合）。
pub fn apply_default_formulas(
  batch : @v3.DanmakuBundle,
  computed_at_ms : UInt64?,
) -> WeightFormulaOutcome {
  let origin_by_id = index_origins(batch)
  let origins_by_record : Map[String, Array[@v3.OriginRecord]] = Map([])
  for link in batch.origin_links {
    let list = match origins_by_record.get(link.record_id) {
      Some(v) => v
      None => {
        let fresh : Array[@v3.OriginRecord] = []
        origins_by_record[link.record_id] = fresh
        fresh
      }
    }
    for att in link.origins {
      match origin_by_id.get(att.origin_id) {
        Some(o) => list.push(o)
        None => ()
      }
    }
  }
  let config_cache : Map[String, @v3.WeightFormulaConfig?] = Map([])
  let used_algos : Map[String, Bool] = Map([])
  let source_algorithm_ids : Array[String] = []
  let mut used_rule_count = 0
  let signals : Array[@v3.WeightSignal] = []
  for r in batch.records {
    let origins = match origins_by_record.get(r.id) {
      Some(v) => v
      None => continue
    }
    let mut has_value = false
    let mut best = 0.0
    let mut record_algo = ""
    let mut multi_algo = false
    for o in origins {
      let cfg_opt = match config_cache.get(o.platform) {
        Some(cached) => cached
        None => {
          let loaded = default_config(o.platform)
          config_cache[o.platform] = loaded
          loaded
        }
      }
      let cfg = match cfg_opt {
        Some(c) => c
        None => continue
      }
      let mut origin_hit = false
      for rule in cfg.rules {
        match eval_rule(rule, o.extensions) {
          Some(v) => {
            let weighted = v * rule.weight
            if !has_value || weighted > best {
              best = weighted
            }
            has_value = true
            origin_hit = true
          }
          None => ()
        }
      }
      if origin_hit {
        if record_algo == "" {
          record_algo = cfg.algorithm_id
        } else if record_algo != cfg.algorithm_id {
          multi_algo = true
        }
        if used_algos.get(cfg.algorithm_id) is None {
          used_algos[cfg.algorithm_id] = true
          source_algorithm_ids.push(cfg.algorithm_id)
          used_rule_count += cfg.rules.length()
        }
      }
    }
    if !has_value {
      continue
    }
    let algo_id = if multi_algo { "dan_any.formula.default" } else { record_algo }
    signals.push({
      target_record_id: r.id,
      value: clamp01(best),
      algorithm_id: algo_id,
      algorithm_version: "1",
      computed_at_ms,
    })
  }
  let effective : @v3.EffectiveWeight = {
    value: 0.0,
    algorithm_id: "dan_any.formula.default",
    source_algorithm_ids,
  }
  let report : @v3.WeightFormulaReport = {
    effective: Some(effective),
    signal_count: signals.length().reinterpret_as_uint(),
    rule_count: used_rule_count.reinterpret_as_uint(),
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
      { kind: @v3.WEIGHT_RULE_LOG2, platform: "iqiyi.raw", signal_key: "likeCount",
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

///| 各平台点赞计数字段：(payload_type, signal_key) 优先顺序。
fn like_count_specs(platform : String) -> Array[(String, String)] {
  match platform {
    "bili" => [("bili.elem", "like_count")]
    "iqiyi" => [("iqiyi.signals", "likeCount"), ("iqiyi.raw", "likeCount")]
    "tencent" => [("tencent.signals", "up_count")]
    "youku" => [("youku.signals", "voteUp")]
    "mgtv" => [("mgtv.signals", "v2_up_count"), ("mgtv.signals", "up")]
    "hanjutv" => [("hanjutv.signals", "lc")]
    "migu" => [("migu.signals", "praiseCount")]
    "sohu" => [("sohu.signals", "fcount")]
    "hongguo" => [("hongguo.signals", "digg_count")]
    "xigua" => [("xigua.signals", "digg_count")]
    "renren" => [("renren.signals", "like_count")]
    "aiyifan" => [("aiyifan.signals", "good")]
    "maiduidui" => [("maiduidui.signals", "likeNum")]
    _ => []
  }
}

///| 记录 ID → 来源记录列表
fn origins_by_record(batch : @v3.DanmakuBundle) -> Map[String, Array[@v3.OriginRecord]] {
  let origin_by_id = index_origins(batch)
  let out : Map[String, Array[@v3.OriginRecord]] = Map([])
  for link in batch.origin_links {
    let list : Array[@v3.OriginRecord] = match out.get(link.record_id) {
      Some(v) => v
      None => {
        let fresh : Array[@v3.OriginRecord] = []
        out[link.record_id] = fresh
        fresh
      }
    }
    for att in link.origins {
      match origin_by_id.get(att.origin_id) {
        Some(o) => list.push(o)
        None => ()
      }
    }
  }
  out
}

///| 从各平台来源信号提取点赞计数，追加 like_count 权重信号并返回报告。
pub fn extract_like_counts(
  batch : @v3.DanmakuBundle,
  computed_at_ms : UInt64?,
) -> (@v3.DanmakuBundle, @v3.LikeCountReport) {
  let origins_by_rec = origins_by_record(batch)
  let entries : Array[@v3.LikeCountEntry] = []
  let signals : Array[@v3.WeightSignal] = batch.weight_signals.copy()
  for r in batch.records {
    let origins : Array[@v3.OriginRecord] = match origins_by_rec.get(r.id) {
      Some(v) => v
      None => []
    }
    let mut found = false
    let mut best : UInt64 = 0UL
    let mut best_platform = ""
    let mut best_key = ""
    for o in origins {
      let specs = like_count_specs(o.platform)
      let mut hit_count : UInt64? = None
      let mut hit_key = ""
      for (payload_type, key) in specs {
        match signal_number(o.extensions, payload_type, key) {
          Some(n) =>
            if !n.is_nan() && !n.is_inf() && n >= 0.0 {
              hit_count = Some(n.to_uint64())
              hit_key = key
              break
            }
          None => ()
        }
      }
      match hit_count {
        Some(c) =>
          if !found || c > best {
            found = true
            best = c
            best_platform = o.platform
            best_key = hit_key
          }
        None => ()
      }
    }
    if !found {
      continue
    }
    entries.push(@v3.LikeCountEntry::{
      record_id: r.id,
      like_count: best,
      platform: best_platform,
      source_key: best_key,
    })
    let value = clamp01(@math.log2(best.to_double() + 1.0) * 0.1)
    signals.push({
      target_record_id: r.id,
      value,
      algorithm_id: LIKE_COUNT_ALGO_ID,
      algorithm_version: LIKE_COUNT_ALGO_VERSION,
      computed_at_ms,
    })
  }
  let out_batch : @v3.DanmakuBundle = { ..batch, weight_signals: signals }
  let report : @v3.LikeCountReport = {
    entries,
    matched_count: entries.length().reinterpret_as_uint(),
    algorithm_id: LIKE_COUNT_ALGO_ID,
    algorithm_version: LIKE_COUNT_ALGO_VERSION,
  }
  (out_batch, report)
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
    @v3.PluginMethodSpec::PluginMethodSpec(
      "apply_default",
      "dan_any.v3.DanmakuBundle",
      "",
      "dan_any.v3.WeightFormulaReport",
      true,
      false,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "extract_like_counts",
      "dan_any.v3.DanmakuBundle",
      "",
      "dan_any.v3.LikeCountReport",
      true,
      false,
    ),
  ])
}

///| 统一插件入口：method="apply" / "apply_default" / "extract_like_counts"，req.payload = DanmakuBundle。
///| apply/apply_default 产出信号写回 bundle.weight_signals（替换已有派生信号）；extract_like_counts 追加信号。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  if req.plugin_id != WEIGHT_FORMULA_PLUGIN_ID {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  if req.method_ != "apply" && req.method_ != "apply_default" &&
    req.method_ != "extract_like_counts" {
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
  if req.method_ == "extract_like_counts" {
    let (out_batch, report) = extract_like_counts(batch, Some(req.created_at_ms))
    return ok_response(out_batch, report)
  }
  let outcome = if req.method_ == "apply_default" {
    apply_default_formulas(batch, Some(req.created_at_ms))
  } else {
    let config : @v3.WeightFormulaConfig = if req.config.length() == 0 {
      Default::default()
    } else {
      let r : Result[@v3.WeightFormulaConfig, Error] = decode_message(req.config)
      match r {
        Ok(v) => v
        Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
      }
    }
    apply_formulas(batch, config, Some(req.created_at_ms))
  }
  ok_response({ ..batch, weight_signals: outcome.signals }, outcome.report)
}

///| 编码成功响应。
fn[T : @lib.Write, R : @lib.Write] ok_response(
  out_batch : T,
  report : R,
) -> @v3.PluginResponse {
  let batch_bytes = match encode_message(out_batch) {
    Some(v) => v
    None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "batch encode failed")
  }
  let report_bytes = match encode_message(report) {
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
