
const DETAOLU_PLUGIN_ID : String = "dan_any.plugin.detaolu"

const ALGO_ID : String = "dan_any.plugin.detaolu"

const ALGO_ID_NON_STRICT : String = "dan_any.plugin.detaolu.non_strict"

const ALGO_VERSION : String = "1"

const LIKE_COUNT_ALGO_ID : String = "dan_any.signal.like_count"

const LIKE_COUNT_RAW_ALGO_ID : String = "dan_any.signal.like_count.raw"

const LIKE_COUNT_ALGO_VERSION : String = "1"

const BOT_DOMAIN : String = "dan_any"

const BOT_ID : String = "detaolu[bot]"

///| 插件输出：过滤/去重后的批次视图 + 报告
pub(all) struct DetaoluOutcome {
  batch : @v3.DanmakuBundle
  report : @v3.DetaoluReport
}

///| 单条记录的文本（非文本/富文本返回空串）
fn text_of(r : @v3.DanmakuRecord) -> String {
  match r.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(t) => t
            _ => ""
          }
        None => ""
      }
    None => ""
  }
}

///| 位置毫秒（缺失 0）
fn position_of(r : @v3.DanmakuRecord) -> UInt {
  match r.data {
    Some(d) =>
      match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
    None => 0U
  }
}

///| placement 编号：用于跨模式开关
fn mode_of(r : @v3.DanmakuRecord) -> Int {
  match r.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.placement {
            @v3.PLACEMENT_SCROLL_RTL => 1
            @v3.PLACEMENT_TOP => 2
            @v3.PLACEMENT_BOTTOM => 3
            _ => 1
          }
        None => 1
      }
    None => 1
  }
}

///| 发送者 "id@domain"
fn sender_of(r : @v3.DanmakuRecord) -> String {
  match r.data {
    Some(d) =>
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) => "\{id.id}@\{id.domain}"
            None => ""
          }
        None => ""
      }
    None => ""
  }
}

///| 文本归一化：末尾标点、空白、全半角（ASCII 范围）
fn normalize(s : String, config : @v3.DetaoluConfig) -> String {
  let mut out : String = s
  if config.trim_space {
    let sb = StringBuilder()
    let mut pending = false
    for ch in out {
      let c = ch
      if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
        pending = true
      } else {
        if pending && sb.to_string().length() > 0 { sb.write_char(' ') }
        pending = false
        sb.write_char(c)
      }
    }
    out = sb.to_string()
  }
  if config.trim_width {
    let sb = StringBuilder()
    for ch in out {
      let cp = ch.to_int()
      if cp >= 0xFF01 && cp <= 0xFF5E {
        sb.write_char((cp - 0xFEE0).to_char().unwrap_or(ch))
      } else {
        sb.write_char(ch)
      }
    }
    out = sb.to_string()
  }
  if config.trim_ending {
    while out.length() > 0 {
      let c = out.get_char(out.length() - 1).unwrap_or(' ')
      if c == '。' || c == '.' || c == '！' || c == '!' || c == '～' || c == '~' || c == '，' || c == ',' {
        out = out[:out.length() - 1].to_owned()
      } else {
        break
      }
    }
  }
  out
}

///| 规则集：预编译 force/whitelist/blacklist，并保留无效正则集合。
pub(all) struct RuleSet {
  force : Array[@danregex.CompiledRule]
  whitelist : Array[@danregex.CompiledRule]
  blacklist : Array[@danregex.CompiledRule]
  blacklist_rules : Array[@v3.DetaoluRegexRule]
  invalid : Array[String]
}

///|
fn push_invalid_pattern(invalid : Array[String], pattern : String) -> Unit {
  if pattern.length() > 0 && !invalid.contains(pattern) {
    invalid.push(pattern)
  }
}

///|
fn compile_rule_list(
  rules : Array[@v3.DetaoluRegexRule],
  invalid : Array[String],
) -> Array[@danregex.CompiledRule] {
  let out : Array[@danregex.CompiledRule] = []
  for rule in rules {
    let compiled = @danregex.compile_rule(
      rule.pattern,
      rule.is_regex,
      flags=rule.flags,
    )
    if compiled.invalid_regex {
      push_invalid_pattern(invalid, rule.pattern)
    }
    out.push(compiled)
  }
  out
}

///| 有效黑名单：配置规则 + blocked_words_raw 解析出的规则。
fn effective_blacklist_rules(
  config : @v3.DetaoluConfig,
) -> Array[@v3.DetaoluRegexRule] {
  let out = config.blacklist.copy()
  match config.blocked_words_raw {
    Some(raw) =>
      if raw.length() > 0 {
        for segment in @danregex.split_blocked_words(raw) {
          let parsed = @danregex.parse_blocked_word(segment)
          out.push(@v3.DetaoluRegexRule::{
            pattern: parsed.pattern,
            is_regex: parsed.is_regex,
            flags: parsed.flags,
          })
        }
      }
    None => ()
  }
  out
}

///|
fn build_rule_set(config : @v3.DetaoluConfig) -> RuleSet {
  let invalid : Array[String] = []
  let force = compile_rule_list(config.force_rules, invalid)
  let whitelist = compile_rule_list(config.whitelist, invalid)
  let blacklist_rules = effective_blacklist_rules(config)
  let blacklist = compile_rule_list(blacklist_rules, invalid)
  { force, whitelist, blacklist, blacklist_rules, invalid }
}

///|
fn compiled_rule_hits(rule : @danregex.CompiledRule, text : String) -> Bool {
  rule.pattern.length() > 0 && rule.matches(text)
}

///| 规则是否命中（正则走编译引擎；无效正则按大小写不敏感字面回退）
fn rule_matches(text : String, rules : Array[@danregex.CompiledRule]) -> Bool {
  for rule in rules {
    if compiled_rule_hits(rule, text) { return true }
  }
  false
}

///| 返回首个命中的黑名单规则下标；未命中返回 -1。
fn match_blacklist_rule(
  text : String,
  rules : Array[@danregex.CompiledRule],
) -> Int {
  for i in 0..<rules.length() {
    if compiled_rule_hits(rules[i], text) { return i }
  }
  -1
}

///| 强制规则：正则用 replace_all，字面按大小写不敏感包含并归一为规则文本。
fn apply_force_rules(
  s : String,
  rules : Array[@danregex.CompiledRule],
) -> String {
  let mut out = s
  for rule in rules {
    let pat = rule.pattern
    if pat == "" { continue }
    if rule.is_regex && !rule.invalid_regex {
      match rule.regex {
        Some(re) =>
          if re.is_match(out) { out = re.replace_all(out, pat) }
        None => ()
      }
    } else if rule.matches(out) ||
      (pat.to_lower() == "233" && out.length() >= 3 && all_same(out, '3')) {
      out = pat
    }
  }
  out
}

///| 字符串是否全为同一字符
fn all_same(s : String, c : Char) -> Bool {
  for ch in s {
    if ch != c { return false }
  }
  true
}

///| 记录 ID → 去重后的来源平台列表
fn origin_platforms_by_record(batch : @v3.DanmakuBundle) -> Map[String, Array[String]] {
  let platform_by_origin : Map[String, String] = Map([])
  for o in batch.origins {
    platform_by_origin[o.id] = @json_ext.origin_platform(batch.origin_metas, o)
  }
  let out : Map[String, Array[String]] = Map([])
  for link in batch.origin_links {
    let list : Array[String] = match out.get(link.record_id) {
      Some(v) => v
      None => {
        let fresh : Array[String] = []
        out[link.record_id] = fresh
        fresh
      }
    }
    for att in link.origins {
      match platform_by_origin.get(att.origin_id) {
        Some(p) => if !list.contains(p) { list.push(p) }
        None => ()
      }
    }
  }
  out
}

///| 簇成员覆盖的不同来源平台数；无来源时按 1 计。
fn distinct_source_count(
  group : Array[@v3.DanmakuRecord],
  origin_platforms : Map[String, Array[String]],
) -> Int {
  let seen : Map[String, Bool] = Map([])
  let mut count = 0
  for m in group {
    match origin_platforms.get(m.id) {
      Some(plats) =>
        for p in plats {
          if !seen.contains(p) {
            seen[p] = true
            count += 1
          }
        }
      None => ()
    }
  }
  if count == 0 { 1 } else { count }
}

///| 合并簇的展示文本：可选追加计数后缀并按不同来源数归一化。
fn merged_display_text(
  group : Array[@v3.DanmakuRecord],
  chosen : String,
  config : @v3.DetaoluConfig,
  origin_platforms : Map[String, Array[String]],
) -> String {
  if config.append_count_suffix != Some(true) || group.length() <= 1 {
    return chosen
  }
  let member_count = group.length()
  let distinct = distinct_source_count(group, origin_platforms)
  let display_count : Int = if config.normalize_by_distinct_origins == Some(true) {
    let v = (member_count.to_double() / distinct.to_double()).round().to_int()
    if v < 1 { 1 } else { v }
  } else {
    member_count
  }
  if display_count <= 1 {
    return chosen
  }
  let fmt = config.count_suffix_format.unwrap_or("{text}\u{200A}x\u{200A}{count}")
  fmt.replace_all(old="{text}", new=chosen).replace_all(old="{count}", new=display_count.to_string())
}

///| 构造黑名单规则命中统计（保留配置顺序）。
fn build_blacklist_stats(
  rules : Array[@v3.DetaoluRegexRule],
  hits : Array[UInt],
  samples : Array[Array[String]],
) -> Array[@v3.DetaoluRuleHitStats] {
  let out : Array[@v3.DetaoluRuleHitStats] = []
  for i in 0..<rules.length() {
    out.push(@v3.DetaoluRuleHitStats::{
      pattern: rules[i].pattern,
      hit_count: hits[i],
      samples: samples[i],
    })
  }
  out
}

///| 编辑距离（Unicode 码点级；阈值截断）
fn edit_distance(a : String, b : String, limit : UInt) -> UInt {
  let n = a.length()
  let m = b.length()
  if n > m + limit.reinterpret_as_int() || m > n + limit.reinterpret_as_int() {
    return limit + 1U
  }
  let prev : Array[UInt] = Array::makei(m + 1, fn(i) { i.reinterpret_as_uint() })
  let curr : Array[UInt] = Array::make(m + 1, 0U)
  for i in 1..=n {
    curr[0] = i.reinterpret_as_uint()
    let ca = a.get_char(i - 1)
    for j in 1..=m {
      let cost = if ca == b.get_char(j - 1) { 0U } else { 1U }
      let v1 = curr[j - 1] + 1U
      let v2 = prev[j] + 1U
      let v3 = prev[j - 1] + cost
      let mut best = if v1 < v2 { v1 } else { v2 }
      if v3 < best { best = v3 }
      curr[j] = best
    }
    for j in 0..=m { prev[j] = curr[j] }
  }
  prev[m]
}

///| 预计算单条记录的聚类特征（避免在内层 O(N*C*M) 循环重复归一化、建字符数组和 2-gram Map）。
pub(all) struct ClusterFeat {
  norm : String
  pos : UInt
  mode : Int
  grams : Map[UInt64, UInt]
  gram_norm_sq : UInt
}

///| 预计算字符级整数 2-gram 频率向量与平方模长（(c1<<32)|c2，避免字符串拼接）。
fn build_2gram_vec(s : String) -> (Map[UInt64, UInt], UInt) {
  let vec : Map[UInt64, UInt] = Map([])
  let mut prev : UInt64 = 0UL
  let mut has_prev = false
  for ch in s {
    let cur = ch.to_int().to_uint64()
    if has_prev {
      let key = (prev << 32) | cur
      vec[key] = match vec.get(key) {
        Some(v) => v + 1U
        None => 1U
      }
    }
    prev = cur
    has_prev = true
  }
  let mut sq : UInt = 0U
  for _, cnt in vec {
    sq += cnt * cnt
  }
  (vec, sq)
}

///| 预计算两条已建向量记录的 2-gram 余弦相似度（0..100）。
fn cosine_2gram_precomputed(
  va : Map[UInt64, UInt],
  na : UInt,
  vb : Map[UInt64, UInt],
  nb : UInt,
) -> UInt {
  if na == 0U || nb == 0U { return 0U }
  let (small, large) = if va.length() <= vb.length() { (va, vb) } else { (vb, va) }
  let mut dot : UInt = 0U
  for g, cnt in small {
    match large.get(g) {
      Some(c2) => dot += cnt * c2
      None => ()
    }
  }
  if dot == 0U { return 0U }
  let lhs = 10000UL * dot.to_uint64() * dot.to_uint64()
  let rhs = na.to_uint64() * nb.to_uint64()
  let sq = lhs / rhs
  let mut lo : UInt = 0U
  let mut hi : UInt = 100U
  while lo < hi {
    let mid = (lo + hi + 1U) / 2U
    let m64 = mid.to_uint64()
    if m64 * m64 <= sq { lo = mid } else { hi = mid - 1U }
  }
  lo
}

///| 使用预计算特征判断两条记录是否相似。
fn similarity_reason_feat(
  fa : ClusterFeat,
  fb : ClusterFeat,
  config : @v3.DetaoluConfig,
) -> String? {
  if fa.norm == fb.norm { return Some("identical") }
  if config.max_edit_distance > 0U &&
    edit_distance(fa.norm, fb.norm, config.max_edit_distance) <=
    config.max_edit_distance {
    return Some("edit_distance")
  }
  if config.max_cosine < 100U &&
    cosine_2gram_precomputed(
      fa.grams,
      fa.gram_norm_sq,
      fb.grams,
      fb.gram_norm_sq,
    ) >= config.max_cosine {
    return Some("cosine_2gram")
  }
  None
}

///| 相似比较前的文本：剥离已有计数后缀（可选）→ 归一化 → 强制规则。
fn prepare_compare_text(
  raw : String,
  config : @v3.DetaoluConfig,
  rule_set : RuleSet,
) -> String {
  let stripped = if config.strip_count_suffix == Some(true) {
    @danformat.strip_count_suffix(raw)
  } else {
    raw
  }
  apply_force_rules(normalize(stripped, config), rule_set.force)
}

///| 预计算单条记录的聚类特征。
fn make_cluster_feat(
  r : @v3.DanmakuRecord,
  config : @v3.DetaoluConfig,
  rule_set : RuleSet,
) -> ClusterFeat {
  let norm = prepare_compare_text(text_of(r), config, rule_set)
  let (grams, gram_norm_sq) : (Map[UInt64, UInt], UInt) = if config.max_cosine < 100U {
    build_2gram_vec(norm)
  } else {
    (Map([]), 0U)
  }
  { norm, pos: position_of(r), mode: mode_of(r), grams, gram_norm_sq }
}

///| 时间点容差模式：时间窗为 0、固定分桶未启用、容差 > 0。
fn tolerance_mode_active(config : @v3.DetaoluConfig) -> Bool {
  if config.time_window_ms != 0U { return false }
  match config.bucket_duration_ms {
    Some(b) => if b != 0U { return false }
    None => ()
  }
  match config.time_point_tolerance_ms {
    Some(tol) => tol > 0U
    None => false
  }
}

///| 固定分桶大小：未配置或 0 表示不启用。
fn effective_bucket_ms(config : @v3.DetaoluConfig) -> UInt {
  match config.bucket_duration_ms {
    Some(b) => if b > 0U { b } else { 0U }
    None => 0U
  }
}

///| 按位置排序并将相邻差 <= tol 的记录归入同一时间点组。
fn tolerance_plan(
  positions : Array[UInt],
  tol : UInt,
) -> (Array[Int], Array[Int]) {
  let n = positions.length()
  let order : Array[Int] = Array::makei(n, fn(i) { i })
  order.sort_by(fn(a, b) {
    let pa = positions[a]
    let pb = positions[b]
    if pa < pb {
      -1
    } else if pa > pb {
      1
    } else if a < b {
      -1
    } else if a > b {
      1
    } else {
      0
    }
  })
  let groups : Array[Int] = Array::make(n, 0)
  let mut gid = 0
  let mut has_prev = false
  let mut prev = 0U
  for k in 0..<n {
    let p = positions[order[k]]
    if has_prev && p - prev > tol { gid += 1 }
    groups[k] = gid
    prev = p
    has_prev = true
  }
  (order, groups)
}

///| 将一条记录插入聚类（普通/分桶模式与时间点组模式共用）。
fn cluster_insert(
  clusters : Array[Array[@v3.DanmakuRecord]],
  cluster_feats : Array[Array[ClusterFeat]],
  cluster_groups : Array[Int],
  reasons : Array[Array[String]],
  r : @v3.DanmakuRecord,
  fr : ClusterFeat,
  whitelist_hit : Bool,
  config : @v3.DetaoluConfig,
  bucket_ms : UInt,
  restrict_group : Bool,
  group_id : Int,
) -> Unit {
  if whitelist_hit {
    clusters.push([r])
    cluster_feats.push([fr])
    cluster_groups.push(group_id)
    reasons.push([])
    return
  }
  let mut target = -1
  let mut hit_reason = ""
  let pos_i64 = fr.pos.to_int64()
  let window_i64 = config.time_window_ms.to_int64()
  for i in 0..<clusters.length() {
    if restrict_group && cluster_groups[i] != group_id { continue }
    let c_feats = cluster_feats[i]
    if !restrict_group {
      let last_pos = c_feats[c_feats.length() - 1].pos
      if bucket_ms > 0U {
        if fr.pos / bucket_ms != last_pos / bucket_ms { continue }
        if config.time_window_ms > 0U &&
          pos_i64 - last_pos.to_int64() > window_i64 {
          continue
        }
      } else if pos_i64 - last_pos.to_int64() > window_i64 {
        continue
      }
    }
    for fm in c_feats {
      if !config.cross_mode && fm.mode != fr.mode { continue }
      match similarity_reason_feat(fm, fr, config) {
        Some(reason) => {
          target = i
          hit_reason = reason
          break
        }
        None => ()
      }
    }
    if target >= 0 { break }
  }
  if target >= 0 {
    clusters[target].push(r)
    cluster_feats[target].push(fr)
    reasons[target].push(hit_reason)
  } else {
    clusters.push([r])
    cluster_feats.push([fr])
    cluster_groups.push(if restrict_group { group_id } else { 0 })
    reasons.push([])
  }
}

///| 合并簇代表文本：出现次数最多；并列取首个。
fn most_common_text(group : Array[@v3.DanmakuRecord]) -> String {
  let counts : Map[String, Int] = Map([])
  for candidate in group {
    let t = text_of(candidate)
    let c = match counts.get(t) {
      Some(v) => v + 1
      None => 1
    }
    counts[t] = c
  }
  let mut chosen = text_of(group[0])
  let mut best_count = 0
  for candidate in group {
    let t = text_of(candidate)
    let c = match counts.get(t) {
      Some(v) => v
      None => 0
    }
    if c > best_count {
      best_count = c
      chosen = t
    }
  }
  chosen
}

///|
fn gradient_of(r : @v3.DanmakuRecord) -> @v3.TextGradient? {
  match r.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => f.gradient
            None => None
          }
        None => None
      }
    None => None
  }
}

///| 代表记录外观：可选继承簇内后续成员的首个可用渐变。
fn representative_appearance(
  group : Array[@v3.DanmakuRecord],
  config : @v3.DetaoluConfig,
) -> @v3.Appearance? {
  let base : @v3.Appearance? = match group[0].data {
    Some(d) => d.appearance
    None => None
  }
  if config.inherit_gradient != Some(true) { return base }
  let mut base_has_gradient = false
  match base {
    Some(a) =>
      match a.font {
        Some(f) =>
          match f.gradient {
            Some(_) => base_has_gradient = true
            None => ()
          }
        None => ()
      }
    None => ()
  }
  if base_has_gradient { return base }
  let mut inherited : @v3.TextGradient? = None
  for i in 1..<group.length() {
    match gradient_of(group[i]) {
      Some(g) => {
        inherited = Some(g)
        break
      }
      None => ()
    }
  }
  match inherited {
    None => base
    Some(g) =>
      match base {
        Some(a) => {
          let font : @v3.FontStyle = match a.font {
            Some(f) =>
              @v3.FontStyle::{
                size_px: f.size_px,
                color_argb: f.color_argb,
                opacity: f.opacity,
                bold: f.bold,
                gradient: Some(g),
              }
            None =>
              @v3.FontStyle::{
                size_px: None,
                color_argb: None,
                opacity: None,
                bold: None,
                gradient: Some(g),
              }
          }
          Some(@v3.Appearance::{ placement: a.placement, font: Some(font) })
        }
        None => {
          let font : @v3.FontStyle = @v3.FontStyle::{
            size_px: None,
            color_argb: None,
            opacity: None,
            bold: None,
            gradient: Some(g),
          }
          Some(@v3.Appearance::{
            placement: @v3.Placement::PLACEMENT_UNSPECIFIED,
            font: Some(font),
          })
        }
      }
  }
}

///| 记录 ID → 其关联的 OriginRecord 列表。
fn origins_by_record(
  batch : @v3.DanmakuBundle,
) -> Map[String, Array[@v3.OriginRecord]] {
  let by_id : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins { by_id[o.id] = o }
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
      match by_id.get(att.origin_id) {
        Some(o) => list.push(o)
        None => ()
      }
    }
  }
  out
}

///| 常见点赞计数字段名（优先级从高到低）。
fn like_extension_keys() -> Array[String] {
  [
    "like_count", "likeCount", "up_count", "v2_up_count", "voteUp",
    "digg_count", "lc", "up", "like",
  ]
}

///| 解析扩展 JSON 对象；非法 UTF-8/JSON 或非对象返回 None。
fn parse_extension_json(
  e : @v3.ExtensionPayload,
) -> Map[String, @jsonlib.Json]? {
  let text : String? = try Some(@utf8.decode(e.data.clamped_view())) catch {
    _ => None
  }
  match text {
    None => None
    Some(s) => {
      let parsed : @jsonlib.Json? = try Some(@jsonlib.parse(s)) catch {
        _ => None
      }
      match parsed {
        Some(@jsonlib.Json::Object(m)) => Some(m)
        _ => None
      }
    }
  }
}

///| 从 JSON 对象读取非负点赞数（数字或整数字符串）。
fn json_like_value(
  m : Map[String, @jsonlib.Json],
  key : String,
) -> Double? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if !n.is_nan() && !n.is_inf() && n >= 0.0 {
        Some(n)
      } else {
        None
      }
    Some(@jsonlib.Json::String(s)) =>
      match @json_ext.parse_int64_str(s) {
        Some(v) => if v >= 0L { Some(v.to_double()) } else { None }
        None => None
      }
    _ => None
  }
}

///| 单条记录的点赞数：raw 权重信号 → 原始扩展字段 → 反演归一化权重信号。
fn record_like_count(
  record_id : String,
  weight_signals : Array[@v3.WeightSignal],
  origin_metas : Array[@v3.OriginMeta],
  origins : Map[String, Array[@v3.OriginRecord]],
) -> Double {
  let mut raw_direct : Double? = None
  let mut normalized_signal : Double? = None
  for sig in weight_signals {
    if sig.target_record_id == record_id {
      let valid = !sig.value.is_nan() && !sig.value.is_inf() && sig.value >= 0.0
      if sig.algorithm_id == LIKE_COUNT_RAW_ALGO_ID {
        if valid {
          match raw_direct {
            Some(prev) => if sig.value > prev { raw_direct = Some(sig.value) }
            None => raw_direct = Some(sig.value)
          }
        }
      } else if sig.algorithm_id == LIKE_COUNT_ALGO_ID {
        if valid && sig.value < 1.0 {
          match normalized_signal {
            Some(prev) =>
              if sig.value > prev { normalized_signal = Some(sig.value) }
            None => normalized_signal = Some(sig.value)
          }
        }
      }
    }
  }
  match raw_direct {
    Some(v) => return v
    None => ()
  }
  match origins.get(record_id) {
    Some(list) =>
      for key in like_extension_keys() {
        for o in list {
          let exts = @json_ext.origin_all_extensions(origin_metas, o)
          for e in exts {
            match parse_extension_json(e) {
              Some(m) =>
                match json_like_value(m, key) {
                  Some(v) => return v
                  None => ()
                }
              None => ()
            }
          }
        }
      }
    None => ()
  }
  match normalized_signal {
    Some(v) => {
      let x = @math.pow(2.0, v * 10.0) - 1.0
      if x.is_nan() || x.is_inf() || x <= 0.0 { 0.0 } else { (x + 0.5).floor() }
    }
    None => 0.0
  }
}

///|
fn cluster_like_sum(
  group : Array[@v3.DanmakuRecord],
  weight_signals : Array[@v3.WeightSignal],
  origin_metas : Array[@v3.OriginMeta],
  origins : Map[String, Array[@v3.OriginRecord]],
) -> Double {
  let mut sum = 0.0
  for m in group {
    sum += record_like_count(m.id, weight_signals, origin_metas, origins)
  }
  sum
}

///|
fn clamp01_double(v : Double) -> Double {
  if v < 0.0 {
    0.0
  } else if v > 1.0 {
    1.0
  } else {
    v
  }
}

///| 给代表记录追加 raw 与归一化两条点赞权重信号。
fn append_like_signals(
  out_signals : Array[@v3.WeightSignal],
  target_id : String,
  sum : Double,
  created_at_ms : UInt64?,
) -> Unit {
  out_signals.push({
    target_record_id: target_id,
    value: sum,
    algorithm_id: LIKE_COUNT_RAW_ALGO_ID,
    algorithm_version: LIKE_COUNT_ALGO_VERSION,
    computed_at_ms: created_at_ms,
  })
  out_signals.push({
    target_record_id: target_id,
    value: clamp01_double(@math.log2(sum + 1.0) * 0.1),
    algorithm_id: LIKE_COUNT_ALGO_ID,
    algorithm_version: LIKE_COUNT_ALGO_VERSION,
    computed_at_ms: created_at_ms,
  })
}

///| 过滤 + 去重主入口。输入不修改；返回展示视图与报告。
pub fn detaolu(
  batch : @v3.DanmakuBundle,
  config : @v3.DetaoluConfig,
  idp : &@identity.RecordIdProvider,
  created_at_ms : UInt64?,
) -> DetaoluOutcome {
  let decisions : Array[@v3.FilterDecision] = []
  let include_decisions = config.include_decisions == Some(true)
  let rule_set = build_rule_set(config)
  let blacklist_rules = rule_set.blacklist_rules
  let kept : Array[@v3.DanmakuRecord] = []
  let mut dropped_count : UInt = 0U
  let ctx = @processing.FilterContext::from_batch(
    batch.records, batch.origins, batch.origin_links, batch.weight_signals,
    @processing.WeightPolicy::new(config.weight_prefixes, @processing.WeightAggregation::Max),
    origin_metas=batch.origin_metas,
  )
  let origin_platforms = origin_platforms_by_record(batch)
  let like_origins : Map[String, Array[@v3.OriginRecord]] = if config.aggregate_likes == Some(true) {
    origins_by_record(batch)
  } else {
    Map([])
  }
  let blacklist_hits : Array[UInt] = Array::make(blacklist_rules.length(), 0U)
  let blacklist_samples : Array[Array[String]] = Array::makei(
    blacklist_rules.length(),
    fn(_) { ([] : Array[String]) },
  )
  let sample_limit = config.blacklist_sample_limit.unwrap_or(5U).reinterpret_as_int()
  let mut __pi = 0
  for r in batch.records {
    __pi += 1
    if __pi % 100 == 0 { @progress.report_current(__pi, batch.records.length()) }
    let text = text_of(r)
    let weight_value : Double = match ctx.weight_by_record.get(r.id) {
      Some(w) => w.value
      None => 0.0
    }
    let low_weight = config.min_weight > 0.0 && weight_value < config.min_weight
    let blacklist_idx = match_blacklist_rule(text, rule_set.blacklist)
    if blacklist_idx >= 0 {
      blacklist_hits[blacklist_idx] = blacklist_hits[blacklist_idx] + 1U
      if blacklist_samples[blacklist_idx].length() < sample_limit {
        blacklist_samples[blacklist_idx].push(text)
      }
      dropped_count += 1U
      if include_decisions {
        decisions.push(@v3.FilterDecision::{
          record_id: r.id,
          kept: false,
          rule_id: Some("blacklist"),
          reason: Some("hit blacklist"),
        })
      }
    } else if low_weight {
      dropped_count += 1U
      if include_decisions {
        decisions.push(@v3.FilterDecision::{
          record_id: r.id,
          kept: false,
          rule_id: Some("min_weight"),
          reason: Some("weight below threshold"),
        })
      }
    } else {
      kept.push(r)
      if include_decisions {
        decisions.push(@v3.FilterDecision::{
          record_id: r.id,
          kept: true,
          rule_id: None,
          reason: None,
        })
      }
    }
  }
  // 预计算全部保留记录的聚类特征一次，消除内层循环重复归一化与 2-gram 分配
  let feats : Array[ClusterFeat] = Array(capacity=kept.length())
  for r in kept {
    feats.push(make_cluster_feat(r, config, rule_set))
  }
  // 时间窗 / 固定分桶 / 时间点组聚类
  let clusters : Array[Array[@v3.DanmakuRecord]] = []
  let cluster_feats : Array[Array[ClusterFeat]] = []
  let cluster_groups : Array[Int] = []
  let reasons : Array[Array[String]] = []
  if tolerance_mode_active(config) {
    let positions : Array[UInt] = Array(capacity=kept.length())
    for fr in feats { positions.push(fr.pos) }
    let (order, group_keys) = tolerance_plan(
      positions,
      config.time_point_tolerance_ms.unwrap_or(0U),
    )
    for k in 0..<order.length() {
      let idx = order[k]
      let r = kept[idx]
      let fr = feats[idx]
      let whitelist_hit = config.keep_whitelist_untouched &&
        rule_matches(text_of(r), rule_set.whitelist)
      cluster_insert(
        clusters, cluster_feats, cluster_groups, reasons, r, fr, whitelist_hit,
        config, 0U, true, group_keys[k],
      )
    }
  } else {
    let bucket_ms = effective_bucket_ms(config)
    for idx in 0..<kept.length() {
      let r = kept[idx]
      let fr = feats[idx]
      let whitelist_hit = config.keep_whitelist_untouched &&
        rule_matches(text_of(r), rule_set.whitelist)
      cluster_insert(
        clusters, cluster_feats, cluster_groups, reasons, r, fr, whitelist_hit,
        config, bucket_ms, false, 0,
      )
    }
  }
  // 生成代表记录与视图
  let algo_id = if config.non_strict { ALGO_ID_NON_STRICT } else { ALGO_ID }
  let out_records : Array[@v3.DanmakuRecord] = []
  let merged_records : Array[@v3.DanmakuRecord] = []
  let merge_groups : Array[@v3.MergeGroup] = []
  let relations : Array[@v3.DanmakuRelation] = []
  let cluster_stats : Array[@v3.DetaoluClusterStats] = []
  let out_signals : Array[@v3.WeightSignal] = batch.weight_signals.copy()
  let mut merged_count : UInt = 0U
  for ci in 0..<clusters.length() {
    let group = clusters[ci]
    if group.length() == 1 {
      out_records.push(group[0])
      continue
    }
    let chosen = most_common_text(group)
    let display_text = merged_display_text(group, chosen, config, origin_platforms)
    let base_data = group[0].data.unwrap()
    let mut tags : Array[@v3.Tag] = []
    match base_data.classification {
      Some(c) => tags = c.tags.copy()
      None => ()
    }
    if !tags.contains(@v3.Tag::TAG_PROTECTED) { tags.push(@v3.Tag::TAG_PROTECTED) }
    let content : @v3.DanmakuContent = @v3.DanmakuContent::{ body: @v3.DanmakuContent_Body::Text(display_text) }
    let appearance = representative_appearance(group, config)
    let data : @v3.Danmaku = {
      time: base_data.time,
      author: Some({ id: Some({ domain: BOT_DOMAIN, id: BOT_ID, }) }),
      classification: Some({ tags, }),
      appearance,
      content: Some(content),
      send_time: base_data.send_time,
    }
    let digest = @digest.semantic_digest(data)
    let merged_id = idp.new_record_id()
    let record : @v3.DanmakuRecord = { id: merged_id, data: Some(data), content_digest: Some(digest) }
    out_records.push(record)
    merged_records.push(record)
    merged_count += 1U
    if config.aggregate_likes == Some(true) {
      let sum = cluster_like_sum(
        group, batch.weight_signals, batch.origin_metas, like_origins,
      )
      append_like_signals(out_signals, merged_id, sum, created_at_ms)
    }
    let member_ids : Array[String] = []
    let senders : Array[String] = []
    for m in group {
      member_ids.push(m.id)
      let s = sender_of(m)
      if s != "" && !senders.contains(s) { senders.push(s) }
    }
    let duration = @rules.cluster_duration_ms(
      position_of(group[0]),
      position_of(group[group.length() - 1]),
    )
    merge_groups.push(@v3.MergeGroup::{
      merged_record_id: merged_id,
      member_ids,
      senders,
      member_count: group.length().reinterpret_as_uint(),
      duration_ms: duration,
      algorithm_id: algo_id,
      algorithm_version: ALGO_VERSION,
    })
    for m in group {
      relations.push(@processing.make_relation(
        merged_id, m.id, @v3.RELATION_DERIVED,
        algo_id, ALGO_VERSION, Some(1.0), created_at_ms,
      ))
    }
    cluster_stats.push(@v3.DetaoluClusterStats::{
      member_count: group.length().reinterpret_as_uint(),
      duration_ms: duration,
      member_ids,
      senders,
      max_similarity: 1.0,
      representative_text: chosen,
      similarity_reasons: reasons[ci],
    })
  }
  let out_batch : @v3.DanmakuBundle = {
    ..batch,
    records: out_records,
    merge_groups,
    relations,
    weight_signals: out_signals,
  }
  let report : @v3.DetaoluReport = @v3.DetaoluReport::{
    algorithm_id: algo_id,
    algorithm_version: ALGO_VERSION,
    input_count: batch.records.length().reinterpret_as_uint(),
    kept_count: (batch.records.length() - dropped_count.reinterpret_as_int()).reinterpret_as_uint(),
    dropped_count,
    merged_count,
    clusters: cluster_stats,
    filter_decisions: decisions,
    blacklist_stats: build_blacklist_stats(blacklist_rules, blacklist_hits, blacklist_samples),
    invalid_patterns: rule_set.invalid,
  }
  { batch: out_batch, report }
}

// ---- 统一插件入口（PluginRequest / PluginResponse envelope） ----

const STRICT_ALGO_ID : String = "dan_any.plugin.detaolu.strict_deduplicate"

const DEDUPE_ALGO_ID : String = "dan_any.plugin.detaolu.dedupe"

const MERGE_ALGO_ID : String = "dan_any.plugin.detaolu.merge"

const SIMILAR_ALGO_ID : String = "dan_any.plugin.detaolu.similar"

const MERGE_BOT_ID : String = "merge[bot]"

const SIMILAR_THRESHOLD : Double = 0.75

const SIMILAR_WINDOW_MS : Int64 = 10000L

///| 内部槽位：单条原样 / 合并组。
priv enum PluginMergeSlot {
  Single(@v3.DanmakuRecord)
  Group(Array[@v3.DanmakuRecord])
}

///| 长度前缀拼接，避免分隔符歧义。
fn key_part(s : String) -> String {
  "\{s.length()}:\{s}"
}

///| 空 bytes（envelope 中缺省字段）。
fn empty_bytes() -> Bytes {
  Bytes::make(0, b'\x00')
}

///| protobuf 消息编码；编码失败返回 None。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///| 构造错误响应。
fn response_error(status : @v3.PluginStatus, error : String) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error }
}

///| 请求时间为 0 时视为未指定。
fn opt_created_at(ms : UInt64) -> UInt64? {
  if ms == 0UL { None } else { Some(ms) }
}

///| 派生记录 ID 的时间种子：0 保持 0。
fn seed_of(ms : UInt64) -> Int64 {
  if ms == 0UL { 0L } else { ms.reinterpret_as_int64() }
}

///| 关联按 record_id 归组。
fn links_by_record(links : Array[@v3.OriginLink]) -> Map[String, Array[@v3.OriginAttachment]] {
  let out : Map[String, Array[@v3.OriginAttachment]] = Map([])
  for l in links {
    match out.get(l.record_id) {
      Some(arr) =>
        for a in l.origins { arr.push(a) }
      None => out[l.record_id] = l.origins.copy()
    }
  }
  out
}

///| origin_id → OriginRecord
fn origins_by_id(origins : Array[@v3.OriginRecord]) -> Map[String, @v3.OriginRecord] {
  let out : Map[String, @v3.OriginRecord] = Map([])
  for o in origins { out[o.id] = o }
  out
}

///| 记录的首个来源（经 origin_links）。
fn primary_origin(
  record_id : String,
  links : Map[String, Array[@v3.OriginAttachment]],
  by_id : Map[String, @v3.OriginRecord],
) -> @v3.OriginRecord? {
  match links.get(record_id) {
    Some(arr) => if arr.length() > 0 { by_id.get(arr[0].origin_id) } else { None }
    None => None
  }
}

///| 合法 digest（sha256 + 32 字节）→ hex 字符串；否则 None。
fn digest_hex(r : @v3.DanmakuRecord) -> String? {
  match r.content_digest {
    Some(d) =>
      if d.algorithm == "sha256" && d.value.length() == 32 {
        Some(@crypto.bytes_to_hex_string(d.value))
      } else {
        None
      }
    None => None
  }
}

///| 严格去重：(platform, platform_id) 跨 format 同键合并为最完整的一条（并列取首条），
///| 删除被折叠记录并归并来源关联与权重信号。
fn strict_deduplicate(batch : @v3.DanmakuBundle) -> (@v3.DanmakuBundle, @v3.DetaoluReport) {
  let by_id = origins_by_id(batch.origins)
  let links = links_by_record(batch.origin_links)
  let keys : Array[String?] = []
  for r in batch.records {
    let mut key : String? = None
    match primary_origin(r.id, links, by_id) {
      Some(o) =>
        match @json_ext.read_platform_id(o) {
          Some(pid) =>
            if !pid.is_empty() {
              key = Some(
                key_part(@json_ext.origin_platform(batch.origin_metas, o)) +
                key_part(pid),
              )
            }
          None => ()
        }
      None => ()
    }
    keys.push(key)
  }
  let origins_by_rec : Map[String, Array[@v3.OriginRecord]] = Map([])
  for rid, atts in links {
    let list : Array[@v3.OriginRecord] = []
    for att in atts {
      match by_id.get(att.origin_id) {
        Some(o) => list.push(o)
        None => ()
      }
    }
    origins_by_rec[rid] = list
  }
  let groups : Map[String, Array[Int]] = Map([])
  for i in 0..<batch.records.length() {
    match keys[i] {
      Some(k) =>
        match groups.get(k) {
          Some(arr) => arr.push(i)
          None => groups[k] = [i]
        }
      None => ()
    }
  }
  let records : Array[@v3.DanmakuRecord] = []
  let survivors : Array[String] = []
  let id_remap : Map[String, String] = Map([])
  let mut removed = 0
  for i in 0..<batch.records.length() {
    match keys[i] {
      None => {
        records.push(batch.records[i])
        survivors.push(batch.records[i].id)
      }
      Some(k) =>
        if groups[k][0] == i {
          let members = groups[k]
          let group_records = members.map(j => batch.records[j])
          let merged = @processing.merge_same_origin_records(
            group_records,
            origins_by_rec,
            batch.origin_metas,
            prefer_later_on_tie=false,
          )
          records.push(merged)
          survivors.push(merged.id)
          let merged_links : Array[@v3.OriginAttachment] = []
          for j in members {
            let member_id = batch.records[j].id
            if member_id != merged.id {
              id_remap[member_id] = merged.id
            }
            match links.get(member_id) {
              Some(arr) =>
                for att in arr {
                  if !merged_links.any(x => x.origin_id == att.origin_id) {
                    merged_links.push(att)
                  }
                }
              None => ()
            }
          }
          if merged_links.length() > 0 {
            links[merged.id] = merged_links
          }
          removed += members.length() - 1
        }
    }
  }
  let origin_links : Array[@v3.OriginLink] = []
  for id in survivors {
    match links.get(id) {
      Some(arr) =>
        if arr.length() > 0 {
          origin_links.push({ record_id: id, origins: arr.copy() })
        }
      None => ()
    }
  }
  let weight_signals = @processing.rebind_weight_signals(
    batch.weight_signals,
    id_remap,
  )
  let report : @v3.DetaoluReport = @v3.DetaoluReport::{
    algorithm_id: STRICT_ALGO_ID,
    algorithm_version: ALGO_VERSION,
    input_count: batch.records.length().reinterpret_as_uint(),
    kept_count: records.length().reinterpret_as_uint(),
    dropped_count: removed.reinterpret_as_uint(),
    merged_count: 0U,
    clusters: [],
    filter_decisions: [],
    blacklist_stats: [],
    invalid_patterns: [],
  }
  ({ ..batch, records, origin_links, weight_signals }, report)
}

///| digest 重复标注 + 同 origin_id 来源合并视图；记录不删除。
fn dedupe_marks(batch : @v3.DanmakuBundle, created_at : UInt64?) -> @v3.DanmakuBundle {
  let groups : Map[String, Array[String]] = Map([])
  let order : Array[String] = []
  for r in batch.records {
    match digest_hex(r) {
      Some(hex) =>
        match groups.get(hex) {
          Some(arr) => arr.push(r.id)
          None => {
            groups[hex] = [r.id]
            order.push(hex)
          }
        }
      None => ()
    }
  }
  let relations = batch.relations.copy()
  for hex in order {
    let ids = groups[hex]
    if ids.length() > 1 {
      ids.sort()
      let mut i = 1
      while i < ids.length() {
        @processing.add_relation(
          relations,
          @processing.make_relation(
            ids[0],
            ids[i],
            @v3.RELATION_DUPLICATE,
            DEDUPE_ALGO_ID,
            ALGO_VERSION,
            Some(1.0),
            created_at,
          ),
        ) |> ignore
        i += 1
      }
    }
  }
  let origin_groups : Map[String, Array[@v3.OriginRecord]] = Map([])
  let origin_order : Array[String] = []
  for o in batch.origins {
    match origin_groups.get(o.id) {
      Some(arr) => arr.push(o)
      None => {
        origin_groups[o.id] = [o]
        origin_order.push(o.id)
      }
    }
  }
  let origins : Array[@v3.OriginRecord] = []
  for id in origin_order { origins.push(@processing.merge_origin_group(origin_groups[id], batch.origin_metas)) }
  { ..batch, relations, origins }
}

///| 合并排序：position → record id，确定性。
fn compare_for_merge(a : @v3.DanmakuRecord, b : @v3.DanmakuRecord) -> Int32 {
  let pa = position_of(a)
  let pb = position_of(b)
  if pa < pb {
    -1
  } else if pa > pb {
    1
  } else if a.id < b.id {
    -1
  } else if a.id > b.id {
    1
  } else {
    0
  }
}

///| placement 编号字符串（合并键的一部分）。
fn placement_key(r : @v3.DanmakuRecord) -> String {
  match r.data {
    Some(d) =>
      match d.appearance {
        Some(a) => a.placement.to_enum().0.to_string()
        None => "0"
      }
    None => "0"
  }
}

///| tag 编号集排序后拼接（合并键的一部分）。
fn tags_key(r : @v3.DanmakuRecord) -> String {
  let nums : Array[UInt] = []
  match r.data {
    Some(d) =>
      match d.classification {
        Some(c) => for t in c.tags { nums.push(t.to_enum().0) }
        None => ()
      }
    None => ()
  }
  nums.sort()
  let sb = StringBuilder()
  for n in nums { sb.write_string("\{n},") }
  sb.to_string()
}

///| 严格键：media + platform + placement + 排序 tags + 文本；非文本不参与合并。
fn merge_key(
  r : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  metas : Array[@v3.OriginMeta],
) -> String? {
  let d = match r.data {
    Some(d) => d
    None => return None
  }
  let text = match d.content {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::Text(t) => t
        _ => return None
      }
    None => return None
  }
  let media = match origin {
    Some(o) =>
      match @json_ext.origin_source_media(metas, o) {
        Some(m) => "\{m.platform}/\{m.media_id}"
        None => ""
      }
    None => ""
  }
  let platform = match origin {
    Some(o) => @json_ext.origin_platform(metas, o)
    None => ""
  }
  Some(
    key_part(media) + key_part(platform) + key_part(placement_key(r)) + key_part(tags_key(r)) +
    key_part(text),
  )
}

///| 构造派生记录、MergeGroup 与 DERIVED 关系。
fn build_merge_slot(
  group : Array[@v3.DanmakuRecord],
  idp : &@identity.RecordIdProvider,
  created_at : UInt64?,
  config : @v3.DetaoluConfig,
) -> (@v3.DanmakuRecord, @v3.MergeGroup, Array[@v3.DanmakuRelation]) {
  let base_data = group[0].data.unwrap()
  let tags = match base_data.classification {
    Some(c) => c.tags.copy()
    None => []
  }
  if !tags.contains(@v3.Tag::TAG_PROTECTED) { tags.push(@v3.Tag::TAG_PROTECTED) }
  let appearance = representative_appearance(group, config)
  let data : @v3.Danmaku = {
    time: base_data.time,
    author: Some({ id: Some({ domain: BOT_DOMAIN, id: MERGE_BOT_ID, }) }),
    classification: Some({ tags, }),
    appearance,
    content: base_data.content,
    send_time: base_data.send_time,
  }
  let digest = @digest.semantic_digest(data)
  let merged_id = idp.new_record_id()
  let record : @v3.DanmakuRecord = { id: merged_id, data: Some(data), content_digest: Some(digest) }
  let member_ids : Array[String] = []
  let senders : Array[String] = []
  for m in group {
    member_ids.push(m.id)
    let s = sender_of(m)
    if s != "" && !senders.contains(s) { senders.push(s) }
  }
  let first_pos = position_of(group[0])
  let last_pos = position_of(group[group.length() - 1])
  let duration = @rules.cluster_duration_ms(first_pos, last_pos)
  let merge_group : @v3.MergeGroup = {
    merged_record_id: merged_id,
    member_ids,
    senders,
    member_count: group.length().reinterpret_as_uint(),
    duration_ms: duration,
    algorithm_id: MERGE_ALGO_ID,
    algorithm_version: ALGO_VERSION,
  }
  let relations : Array[@v3.DanmakuRelation] = []
  for m in group {
    relations.push(
      @processing.make_relation(
        merged_id,
        m.id,
        @v3.RELATION_DERIVED,
        MERGE_ALGO_ID,
        ALGO_VERSION,
        Some(1.0),
        created_at,
      ),
    )
  }
  (record, merge_group, relations)
}

///| v2 风格严格键合并：同键 + 时间窗内聚为派生记录。
fn merge_plugin(
  batch : @v3.DanmakuBundle,
  config : @v3.DetaoluConfig,
  idp : &@identity.RecordIdProvider,
  created_at : UInt64?,
) -> @v3.DanmakuBundle {
  let by_id = origins_by_id(batch.origins)
  let links = links_by_record(batch.origin_links)
  let sorted = batch.records.copy()
  sorted.sort_by(compare_for_merge)
  let slots : Array[PluginMergeSlot] = []
  let buckets : Map[String, Array[Array[@v3.DanmakuRecord]]] = Map([])
  let window = config.time_window_ms.to_int64()
  if window == 0L {
    return { ..batch, records: sorted }
  }
  for r in sorted {
    match merge_key(r, primary_origin(r.id, links, by_id), batch.origin_metas) {
      None => slots.push(PluginMergeSlot::Single(r))
      Some(k) => {
        let bucket : Array[Array[@v3.DanmakuRecord]] = match buckets.get(k) {
          Some(b) => b
          None => {
            buckets[k] = []
            buckets[k]
          }
        }
        let pos = position_of(r).to_int64()
        let mut current : Array[@v3.DanmakuRecord]? = None
        if bucket.length() > 0 {
          let candidate = bucket[bucket.length() - 1]
          let last = position_of(candidate[candidate.length() - 1]).to_int64()
          if pos - last <= window { current = Some(candidate) }
        }
        match current {
          Some(g) => g.push(r)
          None => {
            let g : Array[@v3.DanmakuRecord] = [r]
            bucket.push(g)
            slots.push(PluginMergeSlot::Group(g))
          }
        }
      }
    }
  }
  let out_records : Array[@v3.DanmakuRecord] = []
  let out_signals : Array[@v3.WeightSignal] = batch.weight_signals.copy()
  let like_origins : Map[String, Array[@v3.OriginRecord]] = if config.aggregate_likes == Some(true) {
    origins_by_record(batch)
  } else {
    Map([])
  }
  let merge_groups = batch.merge_groups.copy()
  let relations = batch.relations.copy()
  for slot in slots {
    match slot {
      PluginMergeSlot::Single(r) => out_records.push(r)
      PluginMergeSlot::Group(g) =>
        if g.length() == 1 {
          out_records.push(g[0])
        } else {
          let (record, merge_group, rels) = build_merge_slot(g, idp, created_at, config)
          out_records.push(record)
          if config.aggregate_likes == Some(true) {
            let sum = cluster_like_sum(
              g, batch.weight_signals, batch.origin_metas, like_origins,
            )
            append_like_signals(out_signals, record.id, sum, created_at)
          }
          merge_groups.push(merge_group)
          for rel in rels { relations.push(rel) }
        }
    }
  }
  { ..batch, records: out_records, merge_groups, relations, weight_signals: out_signals }
}

///| 文本精确 + 时间衰减 + 作者加权，评分 ≥ 0.75 建立 RELATION_SIMILAR。
fn similar_plugin(batch : @v3.DanmakuBundle, created_at : UInt64?) -> @v3.DanmakuBundle {
  let relations = batch.relations.copy()
  let n = batch.records.length()
  for i in 0..<n {
    if i % 100 == 0 { @progress.report_current(i, n) }
    let ri = batch.records[i]
    let ti = text_of(ri)
    if ti.is_empty() { continue }
    let pi = position_of(ri).to_int64()
    let ai = sender_of(ri)
    let mut j = i + 1
    while j < n {
      let rj = batch.records[j]
      if text_of(rj) == ti {
        let diff = (pi - position_of(rj).to_int64()).abs()
        if diff < SIMILAR_WINDOW_MS {
          let time_score = 1.0 - diff.to_double() / SIMILAR_WINDOW_MS.to_double()
          let author_score = if ai != "" && ai == sender_of(rj) { 1.0 } else { 0.0 }
          let score = 0.6 + 0.25 * time_score + 0.15 * author_score
          if score >= SIMILAR_THRESHOLD && score > 0.0 {
            let (src, tgt) = if ri.id <= rj.id { (ri.id, rj.id) } else { (rj.id, ri.id) }
            @processing.add_relation(
              relations,
              @processing.make_relation(
                src,
                tgt,
                @v3.RELATION_SIMILAR,
                SIMILAR_ALGO_ID,
                ALGO_VERSION,
                Some(score),
                created_at,
              ),
            ) |> ignore
          }
        }
      }
      j += 1
    }
  }
  { ..batch, relations }
}

///| 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(DETAOLU_PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "run",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.DetaoluConfig",
      "dan_any.v3.DetaoluReport",
      true,
      true,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "strict_deduplicate",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.DetaoluConfig",
      "dan_any.v3.DetaoluReport",
      true,
      false,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "dedupe",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.DetaoluConfig",
      "",
      true,
      false,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "merge",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.DetaoluConfig",
      "",
      true,
      false,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "similar",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.DetaoluConfig",
      "",
      true,
      true,
    ),
  ])
}

///| 插件统一入口：解码 envelope → 按 method 分派 → 编码结果。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  @progress.set_current_name("\{req.plugin_id}:\{req.method_}")
  if req.plugin_id != DETAOLU_PLUGIN_ID {
    return response_error(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  let batch = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(req.payload)) catch {
    _ => return response_error(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "batch decode failed")
  }
  let config = if req.config.length() == 0 {
    @v3.DetaoluConfig::default()
  } else {
    try @v3.DetaoluConfig::read(@lib.BytesReader::from_bytes(req.config)) catch {
      _ => return response_error(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
    }
  }
  let created_at = opt_created_at(req.created_at_ms)
  let mut out_batch : @v3.DanmakuBundle = @v3.DanmakuBundle::default()
  let mut report_bytes : Bytes = empty_bytes()
  match req.method_ {
    "run" => {
      let idp = @identity.DeterministicRecordIdProvider::new(seed_of(req.created_at_ms))
      let outcome = detaolu(batch, config, idp, created_at)
      out_batch = outcome.batch
      report_bytes = match encode_message(outcome.report) {
        Some(v) => v
        None => return response_error(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
      }
    }
    "strict_deduplicate" => {
      let (result, report) = strict_deduplicate(batch)
      out_batch = result
      report_bytes = match encode_message(report) {
        Some(v) => v
        None => return response_error(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
      }
    }
    "dedupe" => {
      out_batch = dedupe_marks(batch, created_at)
      report_bytes = empty_bytes()
    }
    "merge" => {
      let idp = @identity.DeterministicRecordIdProvider::new(seed_of(req.created_at_ms))
      out_batch = merge_plugin(batch, config, idp, created_at)
      report_bytes = empty_bytes()
    }
    "similar" => {
      out_batch = similar_plugin(batch, created_at)
      report_bytes = empty_bytes()
    }
    _ => return response_error(@v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD, "unknown method: \{req.method_}")
  }
  let batch_bytes = match encode_message(out_batch) {
    Some(v) => v
    None => return response_error(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "batch encode failed")
  }
  @v3.PluginResponse::{
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: batch_bytes,
    report: report_bytes,
    error: "",
  }
}
