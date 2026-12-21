// 权重公式插件：从 OriginRecord.extensions 的 <platform>.signals 读取原始信号，
// 按规则计算 0..1 的 WeightSignal，并支持按注入的平台声明执行默认公式与点赞计数提取。
// 本包不依赖任何适配器，也不内置全量平台表；调用方按需注入单个适配器或 adapters/all 总打包表。

///|
pub const WEIGHT_FORMULA_PLUGIN_ID : String = "dan_any.plugin.weight-formula"

///|
pub const LIKE_COUNT_ALGO_ID : String = "dan_any.signal.like_count"

///|
const LIKE_COUNT_ALGO_VERSION : String = "1"

///| 已注入的平台权重配置表（供组件 ABI 的 run_plugin 与函数式通道使用）。
let injected_weight_formulas : Ref[Map[String, @adapter_api.WeightFormulaProfile]] = Ref(
  Map([]),
)

///| 注册单个平台的权重与点赞配置（同 platform 后注册覆盖先注册）。
pub fn register_weight_formula(
  platform : String,
  profile : @adapter_api.WeightFormulaProfile,
) -> Unit {
  if !platform.is_empty() {
    injected_weight_formulas.val[platform] = profile
  }
}

///| 注册跨模块二进制编码的单平台权重配置（PlatformWeightSpec 字节）。
pub fn register_weight_formula_bytes(bytes : Bytes) -> Unit {
  match @adapter_api.decode_weight_formula_profile(bytes) {
    Some(p) => injected_weight_formulas.val[p.platform] = p
    None => ()
  }
}

///| 批量注册跨模块二进制编码的多平台权重配置（PlatformWeightSpecList 字节）。
pub fn register_weight_formulas_bytes(bytes : Bytes) -> Unit {
  for platform, profile in @adapter_api.decode_weight_formula_profiles(bytes) {
    injected_weight_formulas.val[platform] = profile
  }
}

///| 把 Registry 中已注册的平台权重配置全部注入插件。
pub fn register_weight_formulas_from_registry(
  registry : @adapter_api.Registry,
) -> Unit {
  for platform in registry.list_weight_formulas() {
    match registry.get_weight_formula(platform) {
      Some(p) => injected_weight_formulas.val[platform] = p
      None => ()
    }
  }
}

///| 清空已注入的平台权重配置表。
pub fn clear_weight_formulas() -> Unit {
  injected_weight_formulas.val = Map([])
}

///| 查询当前已注入权重配置的平台列表。
pub fn registered_platforms() -> Array[String] {
  injected_weight_formulas.val.keys().collect()
}

///| 查询已注入表中指定平台的默认权重公式（未注入返回 None）。
pub fn default_config(platform : String) -> @v3.WeightFormulaConfig? {
  match injected_weight_formulas.val.get(platform) {
    Some(p) => p.default_formula
    None => None
  }
}

///| 跳过 JSON 空白字节。
fn skip_ws(b : Bytes, pos : Int) -> Int {
  let n = b.length()
  let mut i = pos
  while i < n {
    let c = b[i]
    if c == b' ' || c == b'\t' || c == b'\n' || c == b'\r' {
      i += 1
    } else {
      break
    }
  }
  i
}

///| 跳过当前 JSON 字符串（从开引号之后开始），返回闭引号之后的下标；非法返回 -1。
fn skip_json_str(b : Bytes, start : Int) -> Int {
  let n = b.length()
  let mut i = start
  while i < n {
    let c = b[i]
    if c == b'\\' {
      i += 2
    } else if c == b'"' {
      return i + 1
    } else {
      i += 1
    }
  }
  -1
}

///| 跳过任意 JSON 值，返回其后的下标；非法返回 -1。
fn skip_json_val(b : Bytes, start : Int) -> Int {
  let n = b.length()
  let i = skip_ws(b, start)
  if i >= n { return -1 }
  let c = b[i]
  if c == b'"' {
    return skip_json_str(b, i + 1)
  }
  if c == b'{' || c == b'[' {
    let mut depth = 1
    let mut j = i + 1
    while j < n && depth > 0 {
      let ch = b[j]
      if ch == b'"' {
        j = skip_json_str(b, j + 1)
        if j < 0 { return -1 }
      } else if ch == b'{' || ch == b'[' {
        depth += 1
        j += 1
      } else if ch == b'}' || ch == b']' {
        depth -= 1
        j += 1
      } else {
        j += 1
      }
    }
    return if depth == 0 { j } else { -1 }
  }
  let mut j = i
  while j < n {
    let ch = b[j]
    if ch == b',' || ch == b'}' || ch == b']' || ch == b' ' || ch == b'\t' || ch == b'\n' || ch == b'\r' {
      break
    }
    j += 1
  }
  j
}

///| 零 DOM 字节扫描解析 ASCII 整数/浮点数值；非数字返回 None。
fn parse_ascii_number(b : Bytes, start : Int, end : Int) -> Double? {
  if start >= end { return None }
  let mut i = start
  let neg = if b[i] == b'-' {
    i += 1
    true
  } else {
    false
  }
  if i >= end { return None }
  // 快速路径：纯整数（99% 的点赞数与权重分档）
  let mut int_val : Int64 = 0L
  let mut digits = 0
  let mut all_int = true
  let mut j = i
  while j < end {
    let c = b[j].to_int()
    if c >= 48 && c <= 57 {
      if digits < 15 {
        int_val = @rules.accumulate_decimal_digit(int_val, (c - 48).to_int64())
        digits += 1
      } else {
        all_int = false
        break
      }
      j += 1
    } else {
      all_int = false
      break
    }
  }
  if all_int && digits > 0 {
    return Some(if neg { -(int_val.to_double()) } else { int_val.to_double() })
  }
  // 浮点或科学计数法回退解析（只解码该数值切片，不解析整棵 JSON）
  let num_str : String = try @utf8.decode(b[start:end]) catch { _ => return None }
  let parsed : Double? = try Some(@string.parse_double(num_str)) catch { _ => None }
  match parsed {
    Some(v) if !v.is_nan() && !v.is_inf() => Some(v)
    _ => None
  }
}

///| 判断 b[start:end] 是否与 ASCII 字符串 key 逐字节相等。
fn bytes_eq_ascii(b : Bytes, start : Int, end : Int, key : String) -> Bool {
  let klen = key.length()
  if end - start != klen { return false }
  for k = 0; k < klen; k = k + 1 {
    if b[start + k].to_int() != key[k].to_int() {
      return false
    }
  }
  true
}

///| 零 DOM 字节扫描：从顶层 JSON 对象字节中读取指定 key 的数值（支持 number 及数值 string）。
fn scan_json_object_number(b : Bytes, key : String) -> Double? {
  let n = b.length()
  let mut i = skip_ws(b, 0)
  if i >= n || b[i] != b'{' { return None }
  i += 1
  while true {
    i = skip_ws(b, i)
    if i >= n || b[i] == b'}' { return None }
    if b[i] != b'"' { return None }
    let key_start = i + 1
    let key_end_after = skip_json_str(b, key_start)
    if key_end_after < 0 { return None }
    let key_end = key_end_after - 1
    let matched = bytes_eq_ascii(b, key_start, key_end, key)
    i = skip_ws(b, key_end_after)
    if i >= n || b[i] != b':' { return None }
    i = skip_ws(b, i + 1)
    if i >= n { return None }
    if matched {
      if b[i] == b'"' {
        let s_start = i + 1
        let s_after = skip_json_str(b, s_start)
        if s_after < 0 { return None }
        match parse_ascii_number(b, s_start, s_after - 1) {
          Some(v) => return Some(v)
          None => i = s_after
        }
      } else {
        let v_end = skip_json_val(b, i)
        if v_end < 0 { return None }
        match parse_ascii_number(b, i, v_end) {
          Some(v) => return Some(v)
          None => i = v_end
        }
      }
    } else {
      i = skip_json_val(b, i)
      if i < 0 { return None }
    }
    i = skip_ws(b, i)
    if i < n && b[i] == b',' {
      i += 1
    } else {
      return None
    }
  }
  None
}

///| 从扩展载荷里零 DOM 读取 signal JSON 数值（支持 JSON number 及数值字符串）
fn signal_number(exts : Array[@v3.ExtensionPayload], payload_type : String, key : String) -> Double? {
  for e in exts {
    if e.payload_type == payload_type {
      match scan_json_object_number(e.data, key) {
        Some(v) => return Some(v)
        None => ()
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
  let payload_type =
    if platform.has_suffix(".signals") || platform.has_suffix(".raw") {
      platform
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

///| 对整批应用显式公式配置，产出 WeightSignal（不修改输入）
pub fn apply_formulas(
  batch : @v3.DanmakuBundle,
  config : @v3.WeightFormulaConfig,
  computed_at_ms : UInt64?,
) -> WeightFormulaOutcome {
  let origins_by_rec = origins_by_record(batch)
  let signals : Array[@v3.WeightSignal] = []
  for r in batch.records {
    let origins = match origins_by_rec.get(r.id) {
      Some(v) => v
      None => continue
    }
    let mut hit_count = 0
    let mut best = 0.0
    let mut sum = 0.0
    for rule in config.rules {
      for o in origins {
        match eval_rule(rule, o.extensions) {
          Some(v) => {
            let wv = v * rule.weight
            if hit_count == 0 || wv > best {
              best = wv
            }
            sum += wv
            hit_count += 1
            break
          }
          None => ()
        }
      }
    }
    if hit_count == 0 { continue }
    let combined = match config.aggregation {
      @v3.WEIGHT_AGG_SUM => sum
      @v3.WEIGHT_AGG_WEIGHTED_AVG => sum / hit_count.to_double()
      _ => best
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

fn wf_origin_platform(metas : Array[@v3.OriginMeta], o : @v3.OriginRecord) -> String {
  let idx = @rules.bounded_meta_index(o.meta_index.reinterpret_as_int(), metas.length())
  if idx >= 0 { metas[idx].platform } else { "" }
}

///| 通过注入的 lookup 按来源平台套用默认公式（多来源按 MAX 聚合）。
pub fn apply_default_formulas_with_lookup(
  batch : @v3.DanmakuBundle,
  computed_at_ms : UInt64?,
  lookup : (String) -> @adapter_api.WeightFormulaProfile?,
) -> WeightFormulaOutcome {
  let origins_by_rec = origins_by_record(batch)
  let metas = batch.origin_metas
  let config_cache : Map[String, @v3.WeightFormulaConfig?] = Map([])
  let used_algos : Map[String, Bool] = Map([])
  let source_algorithm_ids : Array[String] = []
  let mut used_rule_count = 0
  let signals : Array[@v3.WeightSignal] = []
  for r in batch.records {
    let origins = match origins_by_rec.get(r.id) {
      Some(v) => v
      None => continue
    }
    let mut has_value = false
    let mut best = 0.0
    let mut record_algo = ""
    let mut multi_algo = false
    for o in origins {
      let plat = wf_origin_platform(metas, o)
      let cfg_opt = match config_cache.get(plat) {
        Some(cached) => cached
        None => {
          let loaded = match lookup(plat) {
            Some(p) => p.default_formula
            None => None
          }
          config_cache[plat] = loaded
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

///| 使用 Registry 中注册的平台配置套用默认公式。
pub fn apply_default_formulas_with_registry(
  batch : @v3.DanmakuBundle,
  computed_at_ms : UInt64?,
  registry : @adapter_api.Registry,
) -> WeightFormulaOutcome {
  apply_default_formulas_with_lookup(batch, computed_at_ms, fn(p) {
    registry.get_weight_formula(p)
  })
}

///| 使用已注入表按来源平台套用默认公式。
pub fn apply_default_formulas(
  batch : @v3.DanmakuBundle,
  computed_at_ms : UInt64?,
) -> WeightFormulaOutcome {
  apply_default_formulas_with_lookup(batch, computed_at_ms, fn(p) {
    injected_weight_formulas.val.get(p)
  })
}

///| 通过注入的 lookup 从各平台来源信号提取点赞计数，追加 like_count 权重信号并返回报告。
pub fn extract_like_counts_with_lookup(
  batch : @v3.DanmakuBundle,
  computed_at_ms : UInt64?,
  lookup : (String) -> @adapter_api.WeightFormulaProfile?,
) -> (@v3.DanmakuBundle, @v3.LikeCountReport) {
  let origins_by_rec = origins_by_record(batch)
  let metas = batch.origin_metas
  let specs_cache : Map[String, Array[(String, String)]] = Map([])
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
      let plat = wf_origin_platform(metas, o)
      let specs = match specs_cache.get(plat) {
        Some(cached) => cached
        None => {
          let loaded = match lookup(plat) {
            Some(p) => p.like_count_specs
            None => []
          }
          specs_cache[plat] = loaded
          loaded
        }
      }
      let mut hit_count : UInt64? = None
      let mut hit_key = ""
      for pair in specs {
        let (payload_type, key) = pair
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
        Some(c) => {
          let next_best = @rules.choose_like_max(found, best, c)
          if !found || next_best > best {
            found = true
            best = next_best
            best_platform = plat
            best_key = hit_key
          }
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

///| 使用 Registry 中注册的平台配置提取点赞计数。
pub fn extract_like_counts_with_registry(
  batch : @v3.DanmakuBundle,
  computed_at_ms : UInt64?,
  registry : @adapter_api.Registry,
) -> (@v3.DanmakuBundle, @v3.LikeCountReport) {
  extract_like_counts_with_lookup(batch, computed_at_ms, fn(p) {
    registry.get_weight_formula(p)
  })
}

///| 使用已注入表提取点赞计数。
pub fn extract_like_counts(
  batch : @v3.DanmakuBundle,
  computed_at_ms : UInt64?,
) -> (@v3.DanmakuBundle, @v3.LikeCountReport) {
  extract_like_counts_with_lookup(batch, computed_at_ms, fn(p) {
    injected_weight_formulas.val.get(p)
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

///| 统一插件入口（显式注入 lookup）。
pub fn run_plugin_with_lookup(
  req : @v3.PluginRequest,
  lookup : (String) -> @adapter_api.WeightFormulaProfile?,
) -> @v3.PluginResponse {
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
    let (out_batch, report) = extract_like_counts_with_lookup(
      batch,
      Some(req.created_at_ms),
      lookup,
    )
    return ok_response(out_batch, report)
  }
  let outcome = if req.method_ == "apply_default" {
    apply_default_formulas_with_lookup(batch, Some(req.created_at_ms), lookup)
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

///| 统一插件入口（显式注入 Registry）。
pub fn run_plugin_with_registry(
  req : @v3.PluginRequest,
  registry : @adapter_api.Registry,
) -> @v3.PluginResponse {
  run_plugin_with_lookup(req, fn(p) { registry.get_weight_formula(p) })
}

///| 统一插件入口（显式传入 PlatformWeightSpecList 编码字节，无全局状态污染）。
pub fn run_plugin_with_profiles_bytes(
  req : @v3.PluginRequest,
  profiles_bytes : Bytes,
) -> @v3.PluginResponse {
  let table = @adapter_api.decode_weight_formula_profiles(profiles_bytes)
  run_plugin_with_lookup(req, fn(p) { table.get(p) })
}

///| 统一插件入口（使用已通过 register_weight_formula* 注入的表）。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  run_plugin_with_lookup(req, fn(p) { injected_weight_formulas.val.get(p) })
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
