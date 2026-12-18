// 腾讯视频 JSON 适配器的扩展载荷构建。
//
// 划分原则（与 sem.mbt 的载荷常量一一对应，每个键唯一归属，不重复不丢弃）：
//   tencent.raw        未单独建模的原始标量
//   tencent.author     nick/head_url/qq_head_url/vuid
//   tencent.bubble     bubble_id/level_pic/head_pic/back_pic/back_color
//   tencent.color      content_style 全量（color/gradient/position/extras）+ highlight_color
//   tencent.signals    show_weight/up_count/content_score/report_like_score/show_like_type
//   tencent.render     track_type/priority/hold_time/content_type/first_tag
//   tencent.quality    barrage_quality（JSON 载体没有）
//   tencent.gift/share/sku/action/parent/reply/first_info/affix/operation
//   tencent.doc        信封级元数据
//   tencent.segment    分片元信息
//
// 关键：`raw` 是**兜底**载荷，只收"没有任何专用载荷真的收下"的键。
// 判断依据是"专用载荷是否真的存下了该键"，不是字段名静态表
// （`content_style: null`、非字符串 `vuid` 这类"存在但形态不符"的值，
// 专用分支拿不到，若不回落到 raw 就永久丢失）。

///|
/// 构建 origin 扩展。
///
/// - `id_captured`：id 是否已进标准语义（来源身份）
/// - `vuid_used` / `uin_used`：这两个键是否已各自被 Author.id 承载（两键独立，
///   因为 vuid 获胜时 uin 仍未承载，必须回落到 raw）
/// - `style` / `track`：调用方已解析好的结果（避免二次解析）
fn build_extensions(
  map : Map[String, @jsonlib.Json],
  id_captured : Bool,
  vuid_used : Bool,
  uin_used : Bool,
  tag : String,
  losses : Array[@v3.FieldLoss],
  style : SpotStyle?,
  track : Int?,
) -> Array[@v3.ExtensionPayload] {
  let out : Array[@v3.ExtensionPayload] = []
  // ---- tencent.author ----
  let author_pairs : Array[(String, @jsonlib.Json)] = []
  push_if_str(author_pairs, "nick", jstr_opt(map, "nick"))
  push_if_str(author_pairs, "head_url", jstr_opt(map, "head_url"))
  push_if_str(author_pairs, "qq_head_url", jstr_opt(map, "qq_head_url"))
  // vuid：字符串优先；数字形态也保留（Author.id 已采纳它，导出必须能写回）
  match map.get("vuid") {
    Some(@jsonlib.Json::String(v)) =>
      if v != "" {
        author_pairs.push(("vuid", @jsonlib.Json::string(v)))
      }
    Some(@jsonlib.Json::Number(n, ..)) =>
      author_pairs.push(("vuid", @jsonlib.Json::string(n.to_int64().to_string())))
    _ => ()
  }
  // uin：当它被选作 Author.id 时仍需保留原值（导出要原样写回 uin 键）
  if uin_used {
    match @json_ext.json_to_int64(map.get("uin")) {
      // Int64 用十进制字符串存：jnum64 走 Double，超 2^53 会损精度
      Some(v) => author_pairs.push(("uin", @jsonlib.Json::string(v.to_string())))
      None => ()
    }
  }
  if author_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_AUTHOR,
        @json_ext.jobj(author_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.bubble ----
  let bubble_pairs : Array[(String, @jsonlib.Json)] = []
  push_if_str(bubble_pairs, "id", jstr_opt(map, "bubble_id"))
  push_if_str(bubble_pairs, "level_pic", jstr_opt(map, "bubble_level"))
  push_if_str(bubble_pairs, "head_pic", jstr_opt(map, "bubble_head"))
  push_if_str(bubble_pairs, "back_pic", jstr_opt(map, "danmu_back_pic"))
  push_if_str(bubble_pairs, "back_color", jstr_opt(map, "danmu_back_color"))
  if bubble_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_BUBBLE,
        @json_ext.jobj(bubble_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.color ----
  let color_pairs : Array[(String, @jsonlib.Json)] = []
  match style {
    Some(st) => {
      if st.primary != "" {
        color_pairs.push(("primary", @jsonlib.Json::string(st.primary)))
      }
      if st.gradient.length() > 0 {
        let gs : Array[@jsonlib.Json] = []
        for g in st.gradient {
          gs.push(@jsonlib.Json::string(g))
        }
        color_pairs.push(("gradient", @jsonlib.Json::array(gs)))
        if st.gradient.length() >= 2 {
          let l = @sem.parse_hex_rgb(st.gradient[0])
          let r = @sem.parse_hex_rgb(st.gradient[1])
          match (l, r) {
            (Some(lv), Some(rv)) =>
              if @sem.is_gradient(lv, rv) {
                color_pairs.push(("is_gradient", @jsonlib.Json::boolean(true)))
              }
            _ => ()
          }
        }
      }
      match st.position {
        Some(p) => color_pairs.push(("position", jnum(p)))
        None => ()
      }
      for pair in st.extras {
        color_pairs.push(pair)
      }
    }
    None => ()
  }
  push_if_str(color_pairs, "highlight_color", jstr_opt(map, "highlight_color"))
  // **原始 content_style 串必须始终保留**（不只是解析失败时）：
  // 它含 gradient 双端、position、animationElementUrl/colorConfigId/lowVipDegree 等
  // 无法从标准语义重建的信息。只存解析结果会让导出侧重新合成一个单色 style，
  // 丢掉右端与 extras（2026-11-29 代码审查 C2 实测）。
  match map.get("content_style") {
    Some(@jsonlib.Json::String(raw)) =>
      if raw != "" {
        color_pairs.push(("content_style_raw", @jsonlib.Json::string(raw)))
      }
    _ => ()
  }
  if color_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_COLOR,
        @json_ext.jobj(color_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.signals（不生成 WeightSignal）----
  let signal_pairs : Array[(String, @jsonlib.Json)] = []
  push_if_num(signal_pairs, "show_weight", jint_opt(map, "show_weight"))
  push_if_num(signal_pairs, "up_count", jint_opt(map, "up_count"))
  push_if_float(signal_pairs, "content_score", jfloat_opt(map, "content_score"))
  push_if_float(
    signal_pairs,
    "report_like_score",
    jfloat_opt(map, "report_like_score"),
  )
  push_if_num(signal_pairs, "show_like_type", jint_opt(map, "show_like_type"))
  if signal_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_SIGNALS,
        @json_ext.jobj(signal_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.render ----
  let render_pairs : Array[(String, @jsonlib.Json)] = []
  match track {
    Some(t) =>
      if t != 0 {
        render_pairs.push(("track_type", jnum(t)))
      }
    None => ()
  }
  push_if_num(render_pairs, "priority", jint_opt(map, "priority"))
  push_if_num(render_pairs, "hold_time", jint_opt(map, "hold_time"))
  push_if_num(render_pairs, "content_type", jint_opt(map, "content_type"))
  push_if_num(render_pairs, "first_tag", jint_opt(map, "first_tag"))
  if render_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_RENDER,
        @json_ext.jobj(render_pairs).stringify(),
      ),
    )
  }
  // ---- 子树原样载荷（relate_sku_info 有专用载荷；gift/share 各自独立）----
  for st in [
    ("gift_info", @sem.TENCENT_EXT_GIFT),
    ("share_item", @sem.TENCENT_EXT_SHARE),
    ("relate_sku_info", @sem.TENCENT_EXT_SKU),
  ] {
    match map.get(st.0) {
      Some(@jsonlib.Json::Null) => ()
      Some(v) =>
        out.push(
          ext(
            @sem.TENCENT_PLATFORM,
            st.1,
            @json_ext.jobj([(st.0, v)]).stringify(),
          ),
        )
      None => ()
    }
  }
  // ---- tencent.raw：未被任何专用载荷**真的**收下的键 ----
  // 判定依据必须是"实际写出的键集合"，不能是字段名静态表：
  // `content_style: {...}`（非字符串）、`nick: 123` 这类"存在但形态不符"的值，
  // 专用分支拿不到，若不回落到 raw 就永久丢失（2026-11-29 代码审查 C1/I2/I3）。
  let claimed : Map[String, Bool] = Map([])
  // 已进标准语义（形态确认）
  claimed["content"] = true
  // time_offset / create_time / track_type 只在解析成功时才算已承接；
  // 畸形值必须回落 raw，否则导出时永久丢失（I3 同类教训）。
  claimed["time_offset"] = match @json_ext.json_to_int64(map.get("time_offset")) {
    Some(v) => @sem.ms_to_position_ms(v) is Some(_)
    None => false
  }
  claimed["create_time"] = match @json_ext.json_to_int64(map.get("create_time")) {
    Some(v) => v > 0L
    None => false
  }
  claimed["track_type"] = match jint_opt(map, "track_type") {
    Some(_) => true
    None => false
  }
  if id_captured {
    claimed["id"] = true
  } else {
    claimed["id"] = false
  }
  claimed["vuid"] = vuid_used && contains_key(author_pairs, "vuid")
  claimed["uin"] = uin_used
  // 专用载荷**实际**存下的键（按各载荷的真实键集判断）
  for pair in [
    ("nick", "nick"), ("head_url", "head_url"), ("qq_head_url", "qq_head_url"),
  ] {
    if author_pairs.length() > 0 && contains_key(author_pairs, pair.0) {
      claimed[pair.1] = true
    }
  }
  for pair in [
    ("bubble_id", "id"), ("bubble_level", "level_pic"), ("bubble_head", "head_pic"),
    ("danmu_back_pic", "back_pic"), ("danmu_back_color", "back_color"),
  ] {
    if contains_key(bubble_pairs, pair.1) {
      claimed[pair.0] = true
    }
  }
  if map.get("content_style") is Some(@jsonlib.Json::String(raw)) && raw != "" {
    claimed["content_style"] = true
  }
  if contains_key(color_pairs, "highlight_color") {
    claimed["highlight_color"] = true
  }
  for pair in [
    ("show_weight", "show_weight"), ("up_count", "up_count"),
    ("content_score", "content_score"), ("report_like_score", "report_like_score"),
    ("show_like_type", "show_like_type"),
  ] {
    if contains_key(signal_pairs, pair.1) {
      claimed[pair.0] = true
    }
  }
  for pair in [
    ("priority", "priority"), ("hold_time", "hold_time"),
    ("content_type", "content_type"), ("first_tag", "first_tag"),
  ] {
    if contains_key(render_pairs, pair.1) {
      claimed[pair.0] = true
    }
  }
  // 子树键已进各自载荷
  for k in ["gift_info", "share_item", "relate_sku_info"] {
    match map.get(k) {
      Some(@jsonlib.Json::Null) => claimed[k] = true
      Some(_) =>
        for st in [
          ("gift_info", @sem.TENCENT_EXT_GIFT),
          ("share_item", @sem.TENCENT_EXT_SHARE),
          ("relate_sku_info", @sem.TENCENT_EXT_SKU),
        ] {
          if st.0 == k {
            claimed[k] = true
          }
        }
      None => ()
    }
  }
  claimed[@sem.TENCENT_DAN_ANY_FIELD] = true
  let raw_pairs : Array[(String, @jsonlib.Json)] = []
  for key in map.keys() {
    match claimed.get(key) {
      Some(true) => continue
      _ => ()
    }
    push_raw(raw_pairs, key, map.get(key))
  }
  let _ = tag
  let _ = losses
  let _ = style
  if raw_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_RAW,
        @json_ext.jobj(raw_pairs).stringify(),
      ),
    )
  }
  out
}

///|
/// pairs 里是否真的写入了该键
fn contains_key(pairs : Array[(String, @jsonlib.Json)], key : String) -> Bool {
  for p in pairs {
    if p.0 == key {
      return true
    }
  }
  false
}
