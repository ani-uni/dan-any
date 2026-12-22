// 同源记录合并原语（导入期去重 / 跨 adapter 合并 / 插件联邦去重共用）。
//
// 同一平台来源身份的多条记录只保留一条：信息最完整的记录胜出，缺失字段由其余记录互补。
// 胜出者并列时，同 adapter 内以最后提交为准（更新语义），跨 adapter 以先出现为准。

///| 标准扩展：标记来源经有损重导入得到。
pub const LOSSY_REIMPORT_EXT_TYPE : String = "dan_any.lossy_reimport"

///| 来源质量分：原生 > 内嵌还原 > 有损重导入。
fn origin_kind_score(o : @v3.OriginRecord, metas : Array[@v3.OriginMeta]) -> Int {
  let meta_lossy = match @json_ext.origin_meta(metas, o) {
    Some(m) => m.extensions.any(e => e.payload_type == LOSSY_REIMPORT_EXT_TYPE)
    None => false
  }
  if meta_lossy {
    0
  } else if @dan_any.is_restored_origin(o) {
    50
  } else {
    100
  }
}

///| 语义保真分：越接近原始语义越高。
fn semantic_fidelity_score(f : @v3.Fidelity) -> Int {
  match f {
    @v3.FIDELITY_EXACT_BYTE => 24
    @v3.FIDELITY_EXACT_SEMANTIC => 16
    @v3.FIDELITY_PARTIAL => 4
    _ => 0
  }
}

///| 扩展载荷去重后的数量。
fn unique_ext_count(exts : Array[@v3.ExtensionPayload]) -> Int {
  let mut count = 0
  for i in 0..<exts.length() {
    let mut dup = false
    for j in 0..<i {
      if exts[j].payload_type == exts[i].payload_type &&
        exts[j].data == exts[i].data {
        dup = true
      }
    }
    if !dup {
      count += 1
    }
  }
  count
}

///| 单个来源的溯源丰富度：来源质量 + 保真 + 已填充的身份字段 + 扩展。
pub fn origin_provenance_score(
  o : @v3.OriginRecord,
  metas : Array[@v3.OriginMeta],
) -> Int {
  let mut score = origin_kind_score(o, metas)
  match @json_ext.origin_fidelity(metas, o) {
    Some(f) => {
      score += semantic_fidelity_score(f.semantic_fidelity)
      if f.byte_fidelity == @v3.FIDELITY_EXACT_BYTE {
        score += 8
      }
    }
    None => ()
  }
  if !o.platform_id.is_empty() {
    score += 6
  }
  if o.source_danmaku is Some(_) {
    score += 4
  }
  if o.source_author is Some(_) {
    score += 4
  }
  let ext_score = unique_ext_count(o.extensions) * 2
  score += if ext_score > 16 { 16 } else { ext_score }
  score
}

///| 富文本块拼接出的纯文本。
fn rich_text_plain(rt : @v3.RichText) -> String {
  let sb = StringBuilder()
  for b in rt.blocks {
    match b.block {
      @v3.RichTextBlock_Block::Text(t) => sb.write_string(t)
      _ => ()
    }
  }
  sb.to_string()
}

///| 内容是否视为缺失（未设置或空文本）。
fn content_missing(c : @v3.DanmakuContent?) -> Bool {
  match c {
    None => true
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::NotSet => true
        @v3.DanmakuContent_Body::Text(t) => t.is_empty()
        @v3.DanmakuContent_Body::RichText(rt) => rt.blocks.is_empty()
        @v3.DanmakuContent_Body::Native(b) => b.length() == 0
      }
  }
}

///| 内容分：富文本 > 原生 > 纯文本。
fn content_score(c : @v3.DanmakuContent?) -> Int {
  if content_missing(c) {
    return 0
  }
  match c {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::RichText(_) => 20
        @v3.DanmakuContent_Body::Native(_) => 18
        @v3.DanmakuContent_Body::Text(_) => 12
        _ => 0
      }
    None => 0
  }
}

///| 作者身份是否可用（非空且非匿名）。
fn author_identified(author : @v3.Author?) -> Bool {
  match author {
    Some(a) =>
      match a.id {
        Some(id) => !id.id.is_empty() && id.id != "anonymous"
        None => false
      }
    None => false
  }
}

///| 发送时间是否已设置。
fn send_time_present(t : @protobuf.Timestamp?) -> Bool {
  match t {
    Some(ts) => ts.seconds != 0L || ts.nanos != 0
    None => false
  }
}

///| 语义体各字段的完整度。
fn semantic_completeness_score(d : @v3.Danmaku) -> Int {
  let mut score = content_score(d.content)
  match d.time {
    Some(t) => {
      if t.position_ms > 0U {
        score += 4
      }
      if t.duration_ms is Some(_) {
        score += 6
      }
    }
    None => ()
  }
  if send_time_present(d.send_time) {
    score += 10
  }
  match d.author {
    Some(a) =>
      match a.id {
        Some(id) => {
          if !id.id.is_empty() && id.id != "anonymous" {
            score += 10
          }
          if !id.domain.is_empty() {
            score += 2
          }
        }
        None => ()
      }
    None => ()
  }
  match d.appearance {
    Some(a) => {
      if a.placement != @v3.PLACEMENT_UNSPECIFIED {
        score += 4
      }
      match a.font {
        Some(f) => {
          if f.size_px is Some(_) {
            score += 4
          }
          if f.color_argb is Some(_) {
            score += 4
          }
          if f.opacity is Some(_) {
            score += 5
          }
          if f.bold is Some(_) {
            score += 3
          }
          match f.gradient {
            Some(_) => score += 8
            None => ()
          }
        }
        None => ()
      }
    }
    None => ()
  }
  match d.classification {
    Some(c) => {
      let tag_score = c.tags.length() * 3
      score += if tag_score > 12 { 12 } else { tag_score }
    }
    None => ()
  }
  score
}

///| 记录完整度：关联来源中最好的来源质量，加上语义体各字段的完整度。
pub fn record_completeness_score(
  r : @v3.DanmakuRecord,
  origins : Array[@v3.OriginRecord],
  metas : Array[@v3.OriginMeta],
) -> Int {
  let mut score = 0
  for o in origins {
    let s = origin_provenance_score(o, metas)
    if s > score {
      score = s
    }
  }
  match r.data {
    Some(d) => score += semantic_completeness_score(d)
    None => ()
  }
  score
}

///| 字体各子字段独立互补；返回新对象，不改动输入。
fn complement_font(
  font : @v3.FontStyle?,
  donor : @v3.FontStyle,
) -> (@v3.FontStyle?, Bool) {
  let base = font.unwrap_or({
    size_px: None,
    color_argb: None,
    opacity: None,
    bold: None,
    gradient: None,
  })
  let size_px = if base.size_px is None { donor.size_px } else { base.size_px }
  let color_argb = if base.color_argb is None {
    donor.color_argb
  } else {
    base.color_argb
  }
  let opacity = if base.opacity is None { donor.opacity } else { base.opacity }
  let bold = if base.bold is None { donor.bold } else { base.bold }
  let gradient = match base.gradient {
    Some(g) => Some(g)
    None => donor.gradient
  }
  let filled : @v3.FontStyle = {
    size_px,
    color_argb,
    opacity,
    bold,
    gradient,
  }
  if filled == base {
    (font, false)
  } else {
    (Some(filled), true)
  }
}

///| 合并同一来源身份的一组记录：完整度最高者胜出，其余记录按完整度从高到低补齐缺失字段。
///| 输出记录沿用胜出记录的 id；输入不被修改。
pub fn merge_same_origin_records(
  group : Array[@v3.DanmakuRecord],
  origins_by_rec : Map[String, Array[@v3.OriginRecord]],
  metas : Array[@v3.OriginMeta],
  prefer_later_on_tie~ : Bool = false,
) -> @v3.DanmakuRecord {
  let scores = group.map(fn(r) {
    record_completeness_score(r, origins_by_rec.get(r.id).unwrap_or([]), metas)
  })
  let mut primary_idx = 0
  for i in 1..<group.length() {
    let take = if prefer_later_on_tie {
      scores[i] >= scores[primary_idx]
    } else {
      scores[i] > scores[primary_idx]
    }
    if take {
      primary_idx = i
    }
  }
  let primary = group[primary_idx]
  let donor_order : Array[Int] = []
  for i in 0..<group.length() {
    if i != primary_idx {
      donor_order.push(i)
    }
  }
  donor_order.sort_by(fn(a, b) {
    if scores[a] > scores[b] {
      -1
    } else if scores[a] < scores[b] {
      1
    } else if a < b {
      -1
    } else {
      1
    }
  })
  let base : @v3.Danmaku = match primary.data {
    Some(d) => d
    None =>
      {
        time: None,
        author: None,
        classification: None,
        appearance: None,
        content: None,
        send_time: None,
      }
  }
  let base_time = base.time.unwrap_or({ position_ms: 0U, duration_ms: None })
  let mut position_ms = base_time.position_ms
  let mut duration_ms = base_time.duration_ms
  let mut has_time = base.time is Some(_)
  let mut author = base.author
  let base_appearance = base.appearance.unwrap_or({
    placement: @v3.PLACEMENT_UNSPECIFIED,
    font: None,
  })
  let mut placement = base_appearance.placement
  let mut font = base_appearance.font
  let base_tags = match base.classification {
    Some(c) => c.tags
    None => []
  }
  let tags = base_tags.copy()
  let mut tags_changed = false
  let mut content = base.content
  let mut send_time = base.send_time
  let mut changed = false
  for di in donor_order {
    let d = match group[di].data {
      Some(d) => d
      None => continue
    }
    match d.time {
      Some(dt) => {
        if duration_ms is None && dt.duration_ms is Some(_) {
          duration_ms = dt.duration_ms
          has_time = true
          changed = true
        }
        if position_ms == 0U && dt.position_ms > 0U {
          position_ms = dt.position_ms
          has_time = true
          changed = true
        }
      }
      None => ()
    }
    if !author_identified(author) &&
      author_identified(d.author) {
      author = d.author
      changed = true
    }
    if !send_time_present(send_time) && send_time_present(d.send_time) {
      send_time = d.send_time
      changed = true
    }
    if content_missing(content) && !content_missing(d.content) {
      content = d.content
      changed = true
    } else {
      match (content, d.content) {
        (
          Some({ body: @v3.DanmakuContent_Body::Text(t) }),
          Some({ body: @v3.DanmakuContent_Body::RichText(rt) }),
        ) =>
          if rich_text_plain(rt) == t {
            content = d.content
            changed = true
          }
        _ => ()
      }
    }
    match d.classification {
      Some(dc) =>
        for t in dc.tags {
          if !tags.contains(t) {
            tags.push(t)
            tags_changed = true
            changed = true
          }
        }
      None => ()
    }
    match d.appearance {
      Some(da) => {
        if placement == @v3.PLACEMENT_UNSPECIFIED &&
          da.placement != @v3.PLACEMENT_UNSPECIFIED {
          placement = da.placement
          changed = true
        }
        match da.font {
          Some(df) => {
            let (filled, font_changed) = complement_font(font, df)
            font = filled
            if font_changed {
              changed = true
            }
          }
          None => ()
        }
      }
      None => ()
    }
  }
  if !changed && primary.content_digest is Some(_) {
    return primary
  }
  let time = if has_time { Some(@v3.DanmakuTime::{ position_ms, duration_ms }) } else { None }
  let appearance = if placement == @v3.PLACEMENT_UNSPECIFIED && font is None {
    base.appearance
  } else {
    Some({ placement, font })
  }
  let classification = if tags_changed {
    Some(@v3.Classification::{ tags, })
  } else {
    base.classification
  }
  let merged : @v3.Danmaku = {
    time,
    author,
    classification,
    appearance,
    content,
    send_time,
  }
  {
    id: primary.id,
    data: Some(merged),
    content_digest: Some(@digest.semantic_digest(merged)),
  }
}

///| 把权重信号的目标记录 id 按映射改写；目标、算法、版本、数值全相同的只留第一条。
pub fn rebind_weight_signals(
  signals : Array[@v3.WeightSignal],
  id_remap : Map[String, String],
) -> Array[@v3.WeightSignal] {
  let out : Array[@v3.WeightSignal] = []
  let seen : Map[String, Bool] = Map([])
  for s in signals {
    let target = match id_remap.get(s.target_record_id) {
      Some(t) => t
      None => s.target_record_id
    }
    let key = "\{target}\u{0}\{s.algorithm_id}\u{0}\{s.algorithm_version}\u{0}\{s.value.to_string()}"
    if seen.contains(key) {
      continue
    }
    seen[key] = true
    if target == s.target_record_id {
      out.push(s)
    } else {
      out.push({ ..s, target_record_id: target })
    }
  }
  out
}

///| 按组键折叠记录组的结果；records / survivors / out_indices 一一对应。
pub(all) struct CollapsedGroups {
  out_indices : Array[Int]
  records : Array[@v3.DanmakuRecord]
  survivors : Array[String]
  removed : Array[String]
  id_remap : Map[String, String]
}

///| 按组键折叠记录：同键多记录合并为一条，位置取首次出现，来源关联并到保留记录的 id，
///| 被折叠记录的 id 记入 id_remap；键在 drop 中的组整组折叠。无键记录原样保留。
///| links 会被更新：保留记录 id 对应合并后的来源关联。
pub fn collapse_record_groups(
  records : Array[@v3.DanmakuRecord],
  links : Map[String, Array[@v3.OriginAttachment]],
  origins : Map[String, @v3.OriginRecord],
  metas : Array[@v3.OriginMeta],
  keys : Array[String?],
  drop : Map[String, Bool],
  prefer_later_on_tie~ : Bool,
) -> CollapsedGroups {
  let origins_by_rec : Map[String, Array[@v3.OriginRecord]] = Map([])
  for rid, atts in links {
    let list : Array[@v3.OriginRecord] = []
    for att in atts {
      match origins.get(att.origin_id) {
        Some(o) => list.push(o)
        None => ()
      }
    }
    origins_by_rec[rid] = list
  }
  let groups : Map[String, Array[Int]] = Map([])
  let order : Array[String] = []
  for i in 0..<records.length() {
    match keys[i] {
      Some(k) =>
        match groups.get(k) {
          Some(arr) => arr.push(i)
          None => {
            groups[k] = [i]
            order.push(k)
          }
        }
      None => ()
    }
  }
  let out_at : Map[Int, @v3.DanmakuRecord] = Map([])
  let survivor_at : Map[Int, String] = Map([])
  let removed : Array[String] = []
  let id_remap : Map[String, String] = Map([])
  for k in order {
    let members = groups[k]
    if drop.contains(k) {
      for _ in members {
        removed.push(k)
      }
      continue
    }
    if members.length() == 1 {
      continue
    }
    let group_records = members.map(i => records[i])
    let merged = merge_same_origin_records(
      group_records,
      origins_by_rec,
      metas,
      prefer_later_on_tie~,
    )
    let merged_links : Array[@v3.OriginAttachment] = []
    for i in members {
      match links.get(records[i].id) {
        Some(atts) =>
          for a in atts {
            append_attachment(merged_links, a)
          }
        None => ()
      }
    }
    if merged_links.length() > 0 {
      links[merged.id] = merged_links
    }
    let mut dropped = members.length() - 1
    while dropped > 0 {
      removed.push(k)
      dropped -= 1
    }
    for i in members {
      let member_id = records[i].id
      if member_id != merged.id {
        id_remap[member_id] = merged.id
      }
    }
    out_at[members[0]] = merged
    survivor_at[members[0]] = merged.id
  }
  let out_indices : Array[Int] = []
  let out_records : Array[@v3.DanmakuRecord] = []
  let survivors : Array[String] = []
  let kept_ids : Map[String, Bool] = Map([])
  for i in 0..<records.length() {
    match keys[i] {
      Some(k) =>
        if groups[k][0] == i && !drop.contains(k) {
          out_indices.push(i)
          out_records.push(out_at.get(i).unwrap_or(records[i]))
          survivors.push(survivor_at.get(i).unwrap_or(records[i].id))
          kept_ids[records[i].id] = true
        }
      None =>
        if !kept_ids.contains(records[i].id) {
          out_indices.push(i)
          out_records.push(records[i])
          survivors.push(records[i].id)
          kept_ids[records[i].id] = true
        }
    }
  }
  { out_indices, records: out_records, survivors, removed, id_remap }
}
