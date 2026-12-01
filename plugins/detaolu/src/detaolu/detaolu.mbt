
const ALGO_ID : String = "dan_any.plugin.detaolu"

const ALGO_VERSION : String = "1"

const BOT_DOMAIN : String = "dan_any"

const BOT_ID : String = "detaolu[bot]"

///| 插件输出：过滤/去重后的批次视图 + 报告
pub(all) struct DetaoluOutcome {
  batch : @v3.ImportBatch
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

///| 强制替换规则（正则按字面前缀/包含简单处理，避免引入正则引擎）
fn apply_force(s : String, config : @v3.DetaoluConfig) -> String {
  let mut out = s
  for rule in config.force_rules {
    let pat = rule.pattern
    if pat == "" { continue }
    if rule.is_regex {
      // 只支持 ^X{n,m}$ 形式的简单重复串，其它按字面处理
      if out.has_prefix("^") && out.has_suffix("$") {
        continue
      }
    }
    if out.contains(pat) || (pat.to_lower() == "233" && out.length() >= 3 && all_same(out, '3')) {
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

///| 规则是否命中（regex=true 时退化为字面包含；WHITELIST/BLACKLIST 语义仍成立）
fn rule_matches(text : String, rules : Array[@v3.DetaoluRegexRule]) -> Bool {
  for rule in rules {
    let p = rule.pattern
    if p != "" && text.to_lower().contains(p.to_lower()) {
      return true
    }
  }
  false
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

///| 2-gram 向量余弦相似度（0..100，越大越相似）
fn cosine_2gram(a : String, b : String) -> UInt {
  let ac : Array[Char] = []
  for ch in a { ac.push(ch) }
  let bc : Array[Char] = []
  for ch in b { bc.push(ch) }
  if ac.length() < 2 || bc.length() < 2 { return 0U }
  let grams : Array[String] = []
  for i in 0..<(ac.length() - 1) {
    grams.push(ac[i].to_string() + ac[i + 1].to_string())
  }
  let va : Map[String, UInt] = Map([])
  for g in grams { va[g] = match va.get(g) {
      Some(v) => v + 1U
      None => 1U
    } }
  let vb : Map[String, UInt] = Map([])
  for i in 0..<(bc.length() - 1) {
    let g = bc[i].to_string() + bc[i + 1].to_string()
    vb[g] = match vb.get(g) {
      Some(v) => v + 1U
      None => 1U
    }
  }
  let mut dot : UInt = 0U
  let mut na : UInt = 0U
  let mut nb : UInt = 0U
  for (g, cnt) in va {
    na += cnt * cnt
    match vb.get(g) {
      Some(c2) => dot += cnt * c2
      None => ()
    }
  }
  for (_, cnt) in vb { nb += cnt * cnt }
  if na == 0U || nb == 0U { return 0U }
  // 10000*dot^2 / (na*nb) = score^2；返回 0..100 的整数下界
  let lhs = 10000UL * dot.to_uint64() * dot.to_uint64()
  let rhs = na.to_uint64() * nb.to_uint64()
  if rhs == 0UL { return 0U }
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

///| 判断两条记录是否相似（返回原因）
fn similarity_reason(
  a : @v3.DanmakuRecord,
  b : @v3.DanmakuRecord,
  config : @v3.DetaoluConfig,
) -> String? {
  let ta = apply_force(normalize(text_of(a), config), config)
  let tb = apply_force(normalize(text_of(b), config), config)
  if ta == tb { return Some("identical") }
  if config.max_edit_distance > 0U && edit_distance(ta, tb, config.max_edit_distance) <= config.max_edit_distance {
    return Some("edit_distance")
  }
  if config.max_cosine < 100U && cosine_2gram(ta, tb) >= config.max_cosine {
    return Some("cosine_2gram")
  }
  None
}

///| 过滤 + 去重主入口。输入不修改；返回展示视图与报告。
pub fn detaolu(
  batch : @v3.ImportBatch,
  config : @v3.DetaoluConfig,
  idp : &@identity.RecordIdProvider,
  created_at_ms : UInt64?,
) -> DetaoluOutcome {
  let decisions : Array[@v3.FilterDecision] = []
  let kept : Array[@v3.DanmakuRecord] = []
  let mut dropped_count : UInt = 0U
  let ctx = @processing.FilterContext::from_batch(
    batch.records, batch.origins, batch.origin_links, batch.weight_signals,
    @processing.WeightPolicy::new(config.weight_prefixes, @processing.WeightAggregation::Max),
  )
  for r in batch.records {
    let text = text_of(r)
    let weight_value : Double = match ctx.weight_by_record.get(r.id) {
      Some(w) => w.value
      None => 0.0
    }
    let low_weight = config.min_weight > 0.0 && weight_value < config.min_weight
    if rule_matches(text, config.blacklist) {
      dropped_count += 1U
      decisions.push(@v3.FilterDecision::{
        record_id: r.id,
        kept: false,
        rule_id: Some("blacklist"),
        reason: Some("hit blacklist"),
      })
    } else if low_weight {
      dropped_count += 1U
      decisions.push(@v3.FilterDecision::{
        record_id: r.id,
        kept: false,
        rule_id: Some("min_weight"),
        reason: Some("weight below threshold"),
      })
    } else {
      kept.push(r)
      decisions.push(@v3.FilterDecision::{
        record_id: r.id,
        kept: true,
        rule_id: None,
        reason: None,
      })
    }
  }
  // 时间窗聚类（按输入顺序，只与窗口内同一簇比较）
  let clusters : Array[Array[@v3.DanmakuRecord]] = []
  let reasons : Array[Array[String]] = []
  for r in kept {
    if config.keep_whitelist_untouched && rule_matches(text_of(r), config.whitelist) {
      clusters.push([r]); reasons.push([]); continue
    }
    let pos = position_of(r)
    let mut target : Int = -1
    for i in 0..<clusters.length() {
      let group = clusters[i]
      let last_pos = position_of(group[group.length() - 1])
      if pos.to_int64() - last_pos.to_int64() <= config.time_window_ms.to_int64() {
        for m2 in group {
          if !config.cross_mode && mode_of(m2) != mode_of(r) { continue }
          match similarity_reason(m2, r, config) {
            Some(reason) => {
              target = i
              reasons[i].push(reason)
              break
            }
            None => ()
          }
        }
      }
      if target >= 0 { break }
    }
    if target >= 0 {
      clusters[target].push(r)
    } else {
      clusters.push([r]); reasons.push([])
    }
  }
  // 生成代表记录与视图
  let out_records : Array[@v3.DanmakuRecord] = []
  let merged_records : Array[@v3.DanmakuRecord] = []
  let merge_groups : Array[@v3.MergeGroup] = []
  let relations : Array[@v3.DanmakuRelation] = []
  let cluster_stats : Array[@v3.DetaoluClusterStats] = []
  let mut merged_count : UInt = 0U
  for ci in 0..<clusters.length() {
    let group = clusters[ci]
    if group.length() == 1 {
      out_records.push(group[0])
      continue
    }
    // 代表文本：出现次数最多；并列取首个（功能优先）
    let mut chosen = text_of(group[0])
    let mut best_count = 0
    for candidate in group {
      let t = text_of(candidate)
      let mut count = 0
      for m in group { if text_of(m) == t { count += 1 } }
      if count > best_count {
        best_count = count
        chosen = t
      }
    }
    let base_data = group[0].data.unwrap()
    let mut tags : Array[@v3.Tag] = []
    match base_data.classification {
      Some(c) => tags = c.tags.copy()
      None => ()
    }
    if !tags.contains(@v3.Tag::TAG_PROTECTED) { tags.push(@v3.Tag::TAG_PROTECTED) }
    let content : @v3.DanmakuContent = @v3.DanmakuContent::{ body: @v3.DanmakuContent_Body::Text(chosen) }
    let data : @v3.Danmaku = {
      time: base_data.time,
      author: Some({ id: Some({ domain: BOT_DOMAIN, id: BOT_ID, }) }),
      classification: Some({ tags, }),
      appearance: base_data.appearance,
      content: Some(content),
      send_time: base_data.send_time,
    }
    let digest = @digest.semantic_digest(data)
    let merged_id = idp.new_record_id()
    let record : @v3.DanmakuRecord = { id: merged_id, data: Some(data), content_digest: Some(digest) }
    out_records.push(record)
    merged_records.push(record)
    merged_count += 1U
    let member_ids : Array[String] = []
    let senders : Array[String] = []
    for m in group {
      member_ids.push(m.id)
      let s = sender_of(m)
      if s != "" && !senders.contains(s) { senders.push(s) }
    }
    let duration = if position_of(group[group.length() - 1]) >= position_of(group[0]) {
      position_of(group[group.length() - 1]) - position_of(group[0])
    } else {
      0U
    }
    merge_groups.push(@v3.MergeGroup::{
      merged_record_id: merged_id,
      member_ids,
      senders,
      member_count: group.length().reinterpret_as_uint(),
      duration_ms: duration,
      algorithm_id: ALGO_ID,
      algorithm_version: ALGO_VERSION,
    })
    for m in group {
      relations.push(@processing.make_relation(
        merged_id, m.id, @v3.RELATION_DERIVED,
        ALGO_ID, ALGO_VERSION, Some(1.0), created_at_ms,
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
  let out_batch : @v3.ImportBatch = {
    ..batch,
    records: out_records,
    merge_groups,
    relations,
  }
  let report : @v3.DetaoluReport = @v3.DetaoluReport::{
    algorithm_id: ALGO_ID,
    algorithm_version: ALGO_VERSION,
    input_count: batch.records.length().reinterpret_as_uint(),
    kept_count: (batch.records.length() - dropped_count.reinterpret_as_int()).reinterpret_as_uint(),
    dropped_count,
    merged_count,
    clusters: cluster_stats,
    filter_decisions: decisions,
  }
  { batch: out_batch, report }
}
