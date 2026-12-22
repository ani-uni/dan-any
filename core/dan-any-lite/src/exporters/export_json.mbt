// Zero-DOM Lite JSON exporters for all 23 exportable JSON formats.

///|
fn pad2_i64(v : Int64) -> String {
  if v < 10L {
    "0\{v}"
  } else {
    v.to_string()
  }
}

///|
fn pad4_i64(v : Int64) -> String {
  if v < 10L {
    "000\{v}"
  } else if v < 100L {
    "00\{v}"
  } else if v < 1000L {
    "0\{v}"
  } else {
    v.to_string()
  }
}

///|
/// Howard Hinnant civil-from-days algorithm: Unix seconds + offset -> formatted datetime string.
fn format_unix_datetime(
  unix_sec : Int64,
  offset_sec : Int64,
  sep : String,
  suffix : String,
) -> String {
  let t = unix_sec + offset_sec
  let mut days = t / 86400L
  let mut rem = t % 86400L
  if rem < 0L {
    rem += 86400L
    days -= 1L
  }
  let h = rem / 3600L
  let mi = rem % 3600L / 60L
  let se = rem % 60L
  let z = days + 719468L
  let era = (if z >= 0L { z } else { z - 146096L }) / 146097L
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let y0 = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let mo = if mp < 10L { mp + 3L } else { mp - 9L }
  let y = if mo <= 2L { y0 + 1L } else { y0 }
  "\{pad4_i64(y)}-\{pad2_i64(mo)}-\{pad2_i64(d)}\{sep}\{pad2_i64(h)}:\{pad2_i64(mi)}:\{pad2_i64(se)}\{suffix}"
}

///|
fn format_color_hex_with_opacity(
  rgb : UInt32,
  opacity : Int32,
  upper : Bool,
) -> String {
  let hex = if upper { format_hex6_upper(rgb) } else { @model.format_hex6(rgb) }
  if opacity >= 0 && opacity < 100 {
    let a = ((opacity * 255 + 50) / 100).reinterpret_as_uint()
    let digits = if upper { "0123456789ABCDEF" } else { "0123456789abcdef" }
    let hi = ((a >> 4) & 0xFU).reinterpret_as_int()
    let lo = (a & 0xFU).reinterpret_as_int()
    let sb = StringBuilder()
    sb.write_char('#')
    sb.write_char(digits[hi].to_int().unsafe_to_char())
    sb.write_char(digits[lo].to_int().unsafe_to_char())
    sb.write_string(hex)
    sb.to_string()
  } else {
    "#\{hex}"
  }
}

///|
fn sanitize_p_token(s : String, fallback : String) -> String {
  if s.length() == 0 {
    return fallback
  }
  let sb = StringBuilder()
  for ch in s {
    if ch != ',' && ch != '\n' && ch != '\r' {
      sb.write_char(ch)
    }
  }
  let cleaned = sb.to_string()
  if cleaned.length() > 0 {
    cleaned
  } else {
    fallback
  }
}

///|
/// 直接向 buf 写入 ddplay p 字段中剔除 `,`/`\r`/`\n` 并做 JSON 字符串转义后的 author（空则写 `0`）。
fn write_ddplay_p_author_escaped(buf : Buffer, s : String) -> Unit {
  let mut wrote = false
  for ch in s {
    if ch == ',' || ch == '\r' || ch == '\n' {
      continue
    }
    wrote = true
    match ch {
      '"' => buf.write_string_utf8("\\\"")
      '\\' => buf.write_string_utf8("\\\\")
      '\t' => buf.write_string_utf8("\\t")
      _ => {
        let cp = ch.to_int()
        if cp < 0x20 {
          let hex = "0123456789abcdef"
          buf.write_string_utf8("\\u00")
          buf.write_byte(hex[(cp >> 4) & 0xF].to_int().to_byte())
          buf.write_byte(hex[cp & 0xF].to_int().to_byte())
        } else {
          @model.write_utf8_codepoint(buf, cp)
        }
      }
    }
  }
  if !wrote {
    buf.write_byte(b'0')
  }
}

///|
pub fn export_ddplay_json(
  records : Array[@model.LiteRecord],
  opts : @model.LiteExportOptions,
) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=64 + n * 80)
  buf.write_string_utf8("{\"count\":")
  @model.write_u64_ascii(buf, n.to_int64().reinterpret_as_uint64())
  buf.write_string_utf8(",\"comments\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let mode_byte = match r.placement {
      @model.PLACEMENT_BOTTOM => b'4'
      @model.PLACEMENT_TOP => b'5'
      @model.PLACEMENT_SCROLL_LTR => b'6'
      _ => b'1'
    }
    buf.write_string_utf8("{\"cid\":")
    if is_ascii_digits(r.id) {
      let mut start = 0
      let n = r.id.length()
      while start + 1 < n && r.id.code_unit_at(start) == 0x30 {
        start += 1
      }
      for k = start; k < n; k = k + 1 {
        buf.write_byte(r.id.code_unit_at(k).to_byte())
      }
    } else {
      @model.write_u64_ascii(buf, (i + 1).to_int64().reinterpret_as_uint64())
    }
    buf.write_string_utf8(",\"p\":\"")
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_byte(b',')
    buf.write_byte(mode_byte)
    buf.write_byte(b',')
    @model.write_u64_ascii(buf, (r.color_rgb & 0xFFFFFFU).to_uint64())
    buf.write_byte(b',')
    write_ddplay_p_author_escaped(buf, r.author)
    buf.write_string_utf8("\",\"m\":")
    @model.write_json_escaped(buf, r.text)
    if opts.ddplay_emit_color_v2 && r.grad_end_rgb >= 0 {
      buf.write_string_utf8(",\"color_v2\":\"")
      @model.write_u64_ascii(buf, (r.color_rgb & 0xFFFFFFU).to_uint64())
      buf.write_byte(b',')
      @model.write_u64_ascii(
        buf,
        (r.grad_end_rgb & 0xFFFFFF).to_int64().reinterpret_as_uint64(),
      )
      buf.write_byte(b'"')
    }
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}")
  buf.to_bytes()
}

///|
pub fn export_tencent_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=64 + n * 180)
  buf.write_string_utf8("{\"barrage_list\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    buf.write_string_utf8("{\"id\":")
    if r.id.length() > 0 {
      @model.write_json_escaped(buf, r.id)
    } else {
      buf.write_byte(b'"')
      @model.write_u64_ascii(buf, (i + 1).to_int64().reinterpret_as_uint64())
      buf.write_byte(b'"')
    }
    buf.write_string_utf8(",\"time_offset\":\"")
    @model.write_u64_ascii(buf, r.position_ms.to_uint64())
    buf.write_string_utf8("\",\"up_count\":\"")
    @model.write_u64_ascii(
      buf,
      (if r.like_count >= 0 { r.like_count } else { 0 })
      .to_int64()
      .reinterpret_as_uint64(),
    )
    buf.write_string_utf8("\",\"create_time\":\"")
    @model.write_u64_ascii(
      buf,
      (if r.send_time > 0L { r.send_time } else { 0L }).reinterpret_as_uint64(),
    )
    buf.write_string_utf8("\",\"content\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"vuid\":")
    @model.write_json_escaped(buf, r.author)
    buf.write_string_utf8(",\"track_type\":")
    buf.write_byte(
      if r.placement == @model.PLACEMENT_TOP {
        b'1'
      } else {
        b'0'
      },
    )
    if r.color_rgb != @model.COLOR_WHITE || r.grad_end_rgb >= 0 {
      let c0 = @model.format_hex6(r.color_rgb)
      let c1 = if r.grad_end_rgb >= 0 {
        @model.format_hex6(r.grad_end_rgb.reinterpret_as_uint())
      } else {
        c0
      }
      buf.write_string_utf8(",\"content_style\":")
      @model.write_json_escaped(
        buf,
        "{\"color\":\"ffffff\",\"gradient_colors\":[\"\{c0}\",\"\{c1}\"],\"position\":1}",
      )
    } else {
      buf.write_string_utf8(",\"content_style\":\"\"")
    }
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}")
  buf.to_bytes()
}

///|
pub fn export_youku_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=96 + n * 160)
  buf.write_string_utf8("{\"code\":1,\"cost\":\"0\",\"data\":{\"count\":")
  buf.write_string_utf8(n.to_string())
  buf.write_string_utf8(",\"scm\":\"0\",\"result\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let id = if r.id.length() > 0 { r.id } else { (i + 1).to_string() }
    let pos = match r.placement {
      @model.PLACEMENT_TOP => 4
      @model.PLACEMENT_BOTTOM => 6
      _ => 3
    }
    let prop_s = "{\"pos\":\{pos},\"color\":\{r.color_rgb & 0xFFFFFFU}}"
    buf.write_string_utf8("{\"id\":")
    @model.write_json_escaped(buf, id)
    buf.write_string_utf8(",\"content\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"playat\":")
    buf.write_string_utf8(r.position_ms.to_string())
    if r.author.length() > 0 {
      buf.write_string_utf8(",\"uid\":")
      @model.write_json_escaped(buf, r.author)
    }
    if r.send_time > 0L {
      buf.write_string_utf8(",\"createtime\":")
      @model.write_json_escaped(
        buf,
        format_unix_datetime(r.send_time, 28800L, " ", ""),
      )
    }
    buf.write_string_utf8(",\"propertis\":")
    @model.write_json_escaped(buf, prop_s)
    if r.like_count >= 0 {
      buf.write_string_utf8(",\"extFields\":{\"voteUp\":")
      buf.write_string_utf8(r.like_count.to_string())
      buf.write_byte(b'}')
    }
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}}")
  buf.to_bytes()
}

///|
pub fn export_mgtv_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=128 + n * 180)
  buf.write_string_utf8(
    "{\"status\":0,\"msg\":\"\",\"seq\":\"0\",\"data\":{\"next\":60000,\"interval\":60,\"total\":",
  )
  buf.write_string_utf8(n.to_string())
  buf.write_string_utf8(",\"items\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let ids = if r.id.length() > 0 { r.id } else { (i + 1).to_string() }
    let v2_pos = match r.placement {
      @model.PLACEMENT_TOP => 1
      @model.PLACEMENT_BOTTOM => 2
      _ => 0
    }
    let cr = ((r.color_rgb >> 16) & 0xFFU).reinterpret_as_int()
    let cg = ((r.color_rgb >> 8) & 0xFFU).reinterpret_as_int()
    let cb = (r.color_rgb & 0xFFU).reinterpret_as_int()
    buf.write_string_utf8("{\"ids\":")
    @model.write_json_escaped(buf, ids)
    buf.write_string_utf8(",\"type\":0,\"uid\":")
    buf.write_string_utf8(
      if is_ascii_digits(r.author) {
        r.author
      } else {
        "0"
      },
    )
    buf.write_string_utf8(",\"content\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"time\":")
    buf.write_string_utf8(r.position_ms.to_string())
    buf.write_string_utf8(",\"v2_position\":")
    buf.write_string_utf8(v2_pos.to_string())
    if r.like_count >= 0 {
      buf.write_string_utf8(",\"v2_up_count\":")
      buf.write_string_utf8(r.like_count.to_string())
    }
    buf.write_string_utf8(",\"v2_color\":{\"color_left\":{\"r\":")
    buf.write_string_utf8(cr.to_string())
    buf.write_string_utf8(",\"g\":")
    buf.write_string_utf8(cg.to_string())
    buf.write_string_utf8(",\"b\":")
    buf.write_string_utf8(cb.to_string())
    if r.grad_end_rgb >= 0 {
      let er = (r.grad_end_rgb >> 16) & 0xFF
      let eg = (r.grad_end_rgb >> 8) & 0xFF
      let eb = r.grad_end_rgb & 0xFF
      buf.write_string_utf8("},\"color_right\":{\"r\":")
      buf.write_string_utf8(er.to_string())
      buf.write_string_utf8(",\"g\":")
      buf.write_string_utf8(eg.to_string())
      buf.write_string_utf8(",\"b\":")
      buf.write_string_utf8(eb.to_string())
      buf.write_string_utf8("}}}")
    } else {
      buf.write_string_utf8("},\"color_right\":{\"r\":-1,\"g\":-1,\"b\":-1}}}")
    }
  }
  buf.write_string_utf8("]}}")
  buf.to_bytes()
}

///|
pub fn export_hanjutv_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=64 + n * 100)
  buf.write_string_utf8("{\"rescode\":0,\"more\":0,\"danmus\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let tp = if r.placement == @model.PLACEMENT_TOP { 2 } else { 1 }
    let sc = r.color_rgb & 0xFFFFFFU
    let ec = if r.grad_end_rgb >= 0 {
      r.grad_end_rgb.reinterpret_as_uint() & 0xFFFFFFU
    } else {
      sc
    }
    buf.write_string_utf8("{\"did\":")
    if is_ascii_digits(r.id) {
      buf.write_string_utf8(r.id)
    } else {
      @model.write_json_escaped(
        buf,
        if r.id.length() > 0 {
          r.id
        } else {
          (i + 1).to_string()
        },
      )
    }
    buf.write_string_utf8(",\"t\":")
    buf.write_string_utf8(r.position_ms.to_string())
    buf.write_string_utf8(",\"con\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"fs\":5,\"sc\":")
    buf.write_string_utf8(sc.to_string())
    buf.write_string_utf8(",\"ec\":")
    buf.write_string_utf8(ec.to_string())
    buf.write_string_utf8(",\"tp\":")
    buf.write_string_utf8(tp.to_string())
    buf.write_string_utf8(",\"lc\":")
    buf.write_string_utf8(
      (if r.like_count >= 0 { r.like_count } else { 0 }).to_string(),
    )
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}")
  buf.to_bytes()
}

///|
pub fn export_hongguo_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=128 + n * 180)
  buf.write_string_utf8(
    "{\"code\":0,\"message\":\"success\",\"data\":{\"data_list\":[",
  )
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let cid = if r.id.length() > 0 { r.id } else { (i + 1).to_string() }
    let pt = match r.placement {
      @model.PLACEMENT_BOTTOM => 1
      @model.PLACEMENT_TOP => 2
      _ => 0
    }
    buf.write_string_utf8("{\"comment\":{\"comment_id\":")
    @model.write_json_escaped(buf, cid)
    buf.write_string_utf8(",\"common\":{\"content\":{\"text\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8("}},\"expand\":{\"offset_time\":")
    buf.write_string_utf8(r.position_ms.to_string())
    buf.write_string_utf8(",\"danmaku_position_type\":")
    buf.write_string_utf8(pt.to_string())
    buf.write_string_utf8("},\"create_timestamp\":")
    buf.write_string_utf8(
      (if r.send_time > 0L { r.send_time } else { 0L }).to_string(),
    )
    if r.like_count >= 0 {
      buf.write_string_utf8(",\"stat\":{\"digg_count\":")
      buf.write_string_utf8(r.like_count.to_string())
      buf.write_byte(b'}')
    }
    buf.write_string_utf8("}}")
  }
  buf.write_string_utf8(
    "],\"extra\":{\"next_query_danmaku_list_time\":30000},\"common_list_info\":{\"cursor\":\"\",\"has_more\":false}}}",
  )
  buf.to_bytes()
}

///|
pub fn export_migu_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=64 + n * 160)
  buf.write_string_utf8("{\"code\":200,\"message\":null,\"body\":{\"result\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let tp = match r.placement {
      @model.PLACEMENT_TOP => "5"
      @model.PLACEMENT_BOTTOM => "4"
      _ => "6"
    }
    buf.write_string_utf8("{\"msg\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"playtime\":")
    buf.write_string_utf8((r.position_ms / 1000U).to_string())
    buf.write_string_utf8(",\"type\":\"")
    buf.write_string_utf8(tp)
    buf.write_string_utf8("\",\"textcolor\":\"")
    buf.write_string_utf8(format_hex6_upper(r.color_rgb))
    buf.write_string_utf8("\",\"uid\":")
    @model.write_json_escaped(buf, r.author)
    buf.write_string_utf8(",\"commentId\":")
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_string_utf8(",\"tsl\":\"")
    buf.write_string_utf8(
      (if r.send_time > 0L { r.send_time * 1000L } else { 0L }).to_string(),
    )
    buf.write_byte(b'"')
    if r.grad_end_rgb >= 0 {
      buf.write_string_utf8(",\"colorList\":\"#")
      buf.write_string_utf8(format_hex6_upper(r.color_rgb))
      buf.write_string_utf8(",#")
      buf.write_string_utf8(
        format_hex6_upper(r.grad_end_rgb.reinterpret_as_uint()),
      )
      buf.write_byte(b'"')
    }
    if r.like_count >= 0 {
      buf.write_string_utf8(",\"praiseCount\":")
      buf.write_string_utf8(r.like_count.to_string())
    }
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}}")
  buf.to_bytes()
}

///|
fn rounded_time_units(
  ms : UInt32,
  unit : UInt32,
) -> UInt32 where {
  proof_require: 0U <= ms && ms <= 4294967295U,
  proof_require: unit == 100U || unit == 1000U,
  proof_ensure: v => 0U <= v && v <= 42949673U,
  proof_ensure: v => v * unit <= ms + unit / 2U && ms < v * unit + unit / 2U,
} {
  let q = ms / unit
  let r = ms % unit
  if r >= unit / 2U {
    q + 1U
  } else {
    q
  }
}

///|
pub fn export_sohu_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=160 + n * 160)
  buf.write_string_utf8(
    "{\"msg\":\"ok\",\"ver\":\"201707\",\"status\":1,\"info\":{\"dfopt\":{\"c\":\"16777215\",\"s\":\"m\",\"m\":\"l\",\"p\":\"t\",\"l\":\"n\"},\"comments\":[",
  )
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let v_sec = rounded_time_units(r.position_ms, 1000U)
    let st = if r.send_time > 0L { r.send_time } else { 0L }
    buf.write_string_utf8("{\"dd\":")
    buf.write_string_utf8(st.to_string())
    buf.write_string_utf8(",\"uid\":")
    @model.write_json_escaped(buf, r.author)
    buf.write_string_utf8(",\"c\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"star\":0,\"t\":{\"c\":\"")
    buf.write_string_utf8((r.color_rgb & 0xFFFFFFU).to_string())
    buf.write_string_utf8(
      "\",\"s\":\"m\",\"m\":\"l\",\"p\":\"t\",\"l\":\"n\"},\"v\":",
    )
    buf.write_string_utf8(v_sec.to_string())
    buf.write_string_utf8(",\"created\":\"")
    buf.write_string_utf8(st.to_string())
    buf.write_string_utf8("\",\"name\":\"\",\"i\":")
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_string_utf8(",\"photo\":\"\",\"fcount\":")
    buf.write_string_utf8(
      (if r.like_count >= 0 { r.like_count } else { 0 }).to_string(),
    )
    buf.write_string_utf8(
      ",\"roleType\":0,\"roleId\":0,\"userVip\":0,\"type\":0}",
    )
  }
  buf.write_string_utf8("]}}")
  buf.to_bytes()
}

///|
pub fn export_renren_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=16 + n * 100)
  buf.write_byte(b'[')
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let st_ms = if r.send_time > 0L { r.send_time * 1000L } else { 0L }
    let like = if r.like_count >= 0 { r.like_count } else { 0 }
    let p_buf = Buffer(capacity=72)
    @model.write_pos_sec_3(p_buf, r.position_ms)
    p_buf.write_string_utf8(",1,25,")
    p_buf.write_string_utf8((r.color_rgb & 0xFFFFFFU).to_string())
    p_buf.write_byte(b',')
    p_buf.write_string_utf8(st_ms.to_string())
    p_buf.write_string_utf8(",0,")
    p_buf.write_string_utf8(sanitize_p_token(r.author, "0"))
    p_buf.write_byte(b',')
    p_buf.write_string_utf8(sanitize_p_token(r.id, (i + 1).to_string()))
    p_buf.write_string_utf8(",0,0,")
    p_buf.write_string_utf8(like.to_string())
    let p_bytes = p_buf.to_bytes()
    let p_str = @model.decode_utf8_lossy(p_bytes, 0, p_bytes.length())
    buf.write_string_utf8("{\"d\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"p\":")
    @model.write_json_escaped(buf, p_str)
    buf.write_string_utf8(",\"a\":\"\",\"e\":\"\"}")
  }
  buf.write_byte(b']')
  buf.to_bytes()
}

///|
pub fn export_leshi_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=64 + n * 180)
  buf.write_string_utf8("{\"code\":200,\"data\":{\"list\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let font = if r.font_size >= 24 {
      "l"
    } else if r.font_size > 0 && r.font_size <= 18 {
      "s"
    } else {
      "m"
    }
    let pos = match r.placement {
      @model.PLACEMENT_TOP => 1
      @model.PLACEMENT_BOTTOM => 3
      _ => 4
    }
    buf.write_string_utf8("{\"uid\":")
    @model.write_json_escaped(buf, r.author)
    buf.write_string_utf8(",\"start\":")
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_string_utf8(",\"txt\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"color\":\"")
    buf.write_string_utf8(@model.format_hex6(r.color_rgb))
    buf.write_string_utf8("\",\"font\":\"")
    buf.write_string_utf8(font)
    buf.write_string_utf8("\",\"type\":\"txt\",\"position\":")
    buf.write_string_utf8(pos.to_string())
    buf.write_string_utf8(",\"addtime\":")
    buf.write_string_utf8(
      (if r.send_time > 0L { r.send_time } else { 0L }).to_string(),
    )
    buf.write_string_utf8(
      ",\"from\":1,\"vip\":0,\"version\":\"0\",\"region\":\"CN\",\"appid\":0,\"sappid\":0,\"platid\":0,\"_id\":",
    )
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("],\"user\":[]}}")
  buf.to_bytes()
}

///|
pub fn export_maiduidui_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=128 + n * 180)
  buf.write_string_utf8(
    "{\"msgType\":0,\"msg\":\"操作成功\",\"data\":[{\"times\":0,\"barrageList\":[",
  )
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let c0 = "#\{format_hex6_upper(r.color_rgb)}"
    buf.write_string_utf8("{\"color\":\"\",\"memberUuid\":")
    @model.write_json_escaped(buf, r.author)
    buf.write_string_utf8(",\"uuid\":")
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_string_utf8(",\"barrageUuid\":\"1\",\"content\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"colorList\":[\"")
    buf.write_string_utf8(c0)
    if r.grad_end_rgb >= 0 {
      buf.write_string_utf8("\",\"#")
      buf.write_string_utf8(
        format_hex6_upper(r.grad_end_rgb.reinterpret_as_uint()),
      )
    }
    buf.write_string_utf8("\"],\"likeNum\":")
    buf.write_string_utf8(
      (if r.like_count >= 0 { r.like_count } else { 0 }).to_string(),
    )
    buf.write_string_utf8(",\"times\":")
    buf.write_string_utf8((r.position_ms / 1000U).to_string())
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}]}")
  buf.to_bytes()
}

///|
pub fn export_aiyifan_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=128 + n * 160)
  buf.write_string_utf8(
    "{\"ret\":200,\"msg\":null,\"data\":{\"code\":0,\"msg\":null,\"info\":[",
  )
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let pos = match r.placement {
      @model.PLACEMENT_TOP => 1
      @model.PLACEMENT_BOTTOM => 2
      _ => 0
    }
    buf.write_string_utf8("{\"guid\":")
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_string_utf8(",\"contxt\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"color\":\"")
    buf.write_string_utf8(
      format_color_hex_with_opacity(r.color_rgb, r.opacity, false),
    )
    buf.write_string_utf8("\",\"second\":")
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_string_utf8(",\"position\":")
    buf.write_string_utf8(pos.to_string())
    buf.write_string_utf8(",\"good\":")
    buf.write_string_utf8(
      (if r.like_count >= 0 { r.like_count } else { 0 }).to_string(),
    )
    buf.write_string_utf8(",\"uid\":")
    @model.write_json_escaped(
      buf,
      if r.author.length() > 0 {
        r.author
      } else {
        "0"
      },
    )
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}}")
  buf.to_bytes()
}

///|
pub fn export_xigua_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=96 + n * 180)
  buf.write_string_utf8(
    "{\"base_resp\":{\"status_code\":0},\"has_more\":false,\"next_offset_time\":0,\"data\":[",
  )
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    buf.write_string_utf8("{\"danmaku_id\":")
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_string_utf8(",\"item_id\":\"\",\"text\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"offset_time\":\"")
    buf.write_string_utf8(r.position_ms.to_string())
    buf.write_string_utf8("\",\"digg_count\":\"")
    buf.write_string_utf8(
      (if r.like_count >= 0 { r.like_count } else { 0 }).to_string(),
    )
    buf.write_string_utf8(
      "\",\"bury_count\":\"0\",\"device_id\":\"0\",\"user_info\":{\"user_id\":",
    )
    @model.write_json_escaped(buf, r.author)
    buf.write_string_utf8("},\"action_status\":0,\"text_color\":\"0x")
    buf.write_string_utf8(@model.format_hex6(r.color_rgb))
    buf.write_string_utf8(
      "\",\"text_scale\":0,\"duration\":\"0\",\"show_digg_num\":false,\"score\":0,\"position_type\":0,\"parent_danmaku_id\":\"0\",\"gradient_colors\":[",
    )
    if r.grad_end_rgb >= 0 {
      buf.write_string_utf8("\"0x")
      buf.write_string_utf8(@model.format_hex6(r.color_rgb))
      buf.write_string_utf8("\",\"0x")
      buf.write_string_utf8(
        @model.format_hex6(r.grad_end_rgb.reinterpret_as_uint()),
      )
      buf.write_byte(b'"')
    }
    buf.write_string_utf8("],\"danmakuType\":0}")
  }
  buf.write_string_utf8("]}")
  buf.to_bytes()
}

///|
pub fn export_baha_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=64 + n * 120)
  buf.write_string_utf8("{\"data\":{\"totalCount\":")
  buf.write_string_utf8(n.to_string())
  buf.write_string_utf8(",\"danmu\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let sn = if is_ascii_digits(r.id) { r.id } else { (i + 1).to_string() }
    let t100 = rounded_time_units(r.position_ms, 100U)
    let pos = match r.placement {
      @model.PLACEMENT_TOP => 1
      @model.PLACEMENT_BOTTOM => 2
      _ => 0
    }
    let sz = if r.font_size >= 27 {
      2
    } else if r.font_size > 0 && r.font_size <= 18 {
      0
    } else {
      1
    }
    buf.write_string_utf8("{\"sn\":")
    buf.write_string_utf8(sn)
    buf.write_string_utf8(",\"text\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"time\":")
    buf.write_string_utf8(t100.to_string())
    buf.write_string_utf8(",\"color\":\"#")
    buf.write_string_utf8(format_hex6_upper(r.color_rgb))
    buf.write_string_utf8("\",\"size\":")
    buf.write_string_utf8(sz.to_string())
    buf.write_string_utf8(",\"position\":")
    buf.write_string_utf8(pos.to_string())
    buf.write_string_utf8(",\"userid\":")
    @model.write_json_escaped(buf, r.author)
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}}")
  buf.to_bytes()
}

///|
pub fn export_dplayer_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=32 + n * 64)
  buf.write_string_utf8("{\"code\":0,\"data\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let tp = match r.placement {
      @model.PLACEMENT_TOP => 1
      @model.PLACEMENT_BOTTOM => 2
      _ => 0
    }
    buf.write_byte(b'[')
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_byte(b',')
    buf.write_string_utf8(tp.to_string())
    buf.write_byte(b',')
    buf.write_string_utf8((r.color_rgb & 0xFFFFFFU).to_string())
    buf.write_byte(b',')
    @model.write_json_escaped(buf, r.author)
    buf.write_byte(b',')
    @model.write_json_escaped(buf, r.text)
    buf.write_byte(b']')
  }
  buf.write_string_utf8("]}")
  buf.to_bytes()
}

///|
pub fn export_artplayer_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=32 + n * 96)
  buf.write_string_utf8("{\"danmuku\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let mode = match r.placement {
      @model.PLACEMENT_TOP => 1
      @model.PLACEMENT_BOTTOM => 2
      _ => 0
    }
    buf.write_string_utf8("{\"text\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"time\":")
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_string_utf8(",\"mode\":")
    buf.write_string_utf8(mode.to_string())
    buf.write_string_utf8(",\"color\":\"#")
    buf.write_string_utf8(format_hex6_upper(r.color_rgb))
    buf.write_string_utf8("\",\"border\":false,\"style\":{}")
    if r.id.length() > 0 {
      buf.write_string_utf8(",\"id\":")
      @model.write_json_escaped(buf, r.id)
    }
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}")
  buf.to_bytes()
}

///|
pub fn export_animeko_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=32 + n * 120)
  buf.write_string_utf8("{\"danmakuList\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let loc = match r.placement {
      @model.PLACEMENT_TOP => "TOP"
      @model.PLACEMENT_BOTTOM => "BOTTOM"
      _ => "NORMAL"
    }
    buf.write_string_utf8("{\"id\":")
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_string_utf8(",\"senderId\":")
    @model.write_json_escaped(buf, r.author)
    buf.write_string_utf8(",\"danmakuInfo\":{\"playTime\":")
    buf.write_string_utf8(r.position_ms.to_string())
    buf.write_string_utf8(",\"color\":")
    buf.write_string_utf8((r.color_rgb & 0xFFFFFFU).to_string())
    buf.write_string_utf8(",\"text\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"location\":\"")
    buf.write_string_utf8(loc)
    buf.write_string_utf8("\"}}")
  }
  buf.write_string_utf8("]}")
  buf.to_bytes()
}

///|
pub fn export_vod_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=64 + n * 100)
  buf.write_string_utf8("{\"code\":23,\"name\":\"\",\"danum\":")
  buf.write_string_utf8(n.to_string())
  buf.write_string_utf8(",\"danmuku\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let mode = match r.placement {
      @model.PLACEMENT_TOP => "top"
      @model.PLACEMENT_BOTTOM => "bottom"
      _ => "right"
    }
    let fs = if r.font_size > 0 {
      r.font_size
    } else {
      @model.DEFAULT_FONT_SIZE
    }
    buf.write_string_utf8("[\"")
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_string_utf8("\",\"")
    buf.write_string_utf8(mode)
    buf.write_string_utf8("\",\"#")
    buf.write_string_utf8(format_hex6_upper(r.color_rgb))
    buf.write_string_utf8("\",")
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_byte(b',')
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"\",\"\",\"")
    buf.write_string_utf8(fs.to_string())
    buf.write_string_utf8("px\",\"\"]")
  }
  buf.write_string_utf8("]}")
  buf.to_bytes()
}

///|
pub fn export_5dm_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=64 + n * 120)
  buf.write_string_utf8("{\"code\":0,\"records\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    buf.write_string_utf8("{\"id\":")
    if is_ascii_digits(r.id) {
      buf.write_string_utf8(r.id)
    } else if r.id.length() > 0 {
      @model.write_json_escaped(buf, r.id)
    } else {
      buf.write_string_utf8((i + 1).to_string())
    }
    buf.write_string_utf8(",\"time\":")
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_string_utf8(",\"text\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("],\"data\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let tp = match r.placement {
      @model.PLACEMENT_TOP => 1
      @model.PLACEMENT_BOTTOM => 2
      _ => 0
    }
    buf.write_byte(b'[')
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_byte(b',')
    buf.write_string_utf8(tp.to_string())
    buf.write_byte(b',')
    buf.write_string_utf8((r.color_rgb & 0xFFFFFFU).to_string())
    buf.write_byte(b',')
    @model.write_json_escaped(
      buf,
      if r.author.length() > 0 {
        r.author
      } else {
        "0"
      },
    )
    buf.write_byte(b',')
    @model.write_json_escaped(buf, r.text)
    buf.write_byte(b']')
  }
  buf.write_string_utf8("]}")
  buf.to_bytes()
}

///|
pub fn export_lanerc_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=64 + n * 100)
  buf.write_string_utf8("{\"old_barrages\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let pos = match r.placement {
      @model.PLACEMENT_TOP => 1
      @model.PLACEMENT_BOTTOM => 2
      _ => 0
    }
    buf.write_string_utf8("{\"id\":")
    if is_ascii_digits(r.id) {
      buf.write_string_utf8(r.id)
    } else if r.id.length() > 0 {
      @model.write_json_escaped(buf, r.id)
    } else {
      buf.write_string_utf8((i + 1).to_string())
    }
    buf.write_string_utf8(",\"second\":")
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_string_utf8(",\"content\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"position\":")
    buf.write_string_utf8(pos.to_string())
    buf.write_string_utf8(",\"bcolor\":\"")
    buf.write_string_utf8(
      format_color_hex_with_opacity(r.color_rgb, r.opacity, true),
    )
    buf.write_string_utf8("\"}")
  }
  buf.write_string_utf8("],\"new_barrages\":[]}")
  buf.to_bytes()
}

///|
pub fn export_jiongciyuan_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=96 + n * 140)
  buf.write_string_utf8(
    "{\"code\":200,\"message\":\"success\",\"data\":{\"total\":",
  )
  buf.write_string_utf8(n.to_string())
  buf.write_string_utf8(",\"items\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let tp = match r.placement {
      @model.PLACEMENT_TOP => 2
      @model.PLACEMENT_BOTTOM => 4
      _ => 0
    }
    let alpha = if r.opacity >= 0 && r.opacity < 100 {
      (r.opacity * 255 + 50) / 100
    } else {
      255
    }
    let argb_i32 = (alpha << 24) | (r.color_rgb.reinterpret_as_int() & 0xFFFFFF)
    let inner_buf = Buffer(capacity=64)
    inner_buf.write_string_utf8("{\"content\":")
    @model.write_json_escaped(inner_buf, r.text)
    inner_buf.write_string_utf8(",\"color\":")
    inner_buf.write_string_utf8(argb_i32.to_string())
    inner_buf.write_string_utf8(",\"type\":")
    inner_buf.write_string_utf8(tp.to_string())
    inner_buf.write_byte(b'}')
    let inner_bytes = inner_buf.to_bytes()
    let inner_str = @model.decode_utf8_lossy(
      inner_bytes,
      0,
      inner_bytes.length(),
    )
    buf.write_string_utf8("{\"id\":")
    if is_ascii_digits(r.id) {
      buf.write_string_utf8(r.id)
    } else if r.id.length() > 0 {
      @model.write_json_escaped(buf, r.id)
    } else {
      buf.write_string_utf8((i + 1).to_string())
    }
    buf.write_string_utf8(",\"uid\":")
    if is_ascii_digits(r.author) {
      buf.write_string_utf8(r.author)
    } else if r.author.length() > 0 {
      @model.write_json_escaped(buf, r.author)
    } else {
      buf.write_string_utf8("0")
    }
    buf.write_string_utf8(",\"time_point\":")
    buf.write_string_utf8(r.position_ms.to_string())
    buf.write_string_utf8(",\"content\":")
    @model.write_json_escaped(buf, inner_str)
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("]}}")
  buf.to_bytes()
}

///|
pub fn export_dongmanguo_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=128 + n * 160)
  buf.write_string_utf8(
    "{\"code\":200,\"success\":true,\"msg\":\"操作成功\",\"data\":{\"poolKey\":\"video:0\",\"total\":",
  )
  buf.write_string_utf8(n.to_string())
  buf.write_string_utf8(",\"list\":[")
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let tp = match r.placement {
      @model.PLACEMENT_TOP => 1
      @model.PLACEMENT_BOTTOM => 2
      _ => 0
    }
    let fs = if r.font_size == 18 || r.font_size == 25 || r.font_size == 36 {
      r.font_size
    } else {
      25
    }
    buf.write_string_utf8("{\"id\":")
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_string_utf8(",\"text\":")
    @model.write_json_escaped(buf, r.text)
    buf.write_string_utf8(",\"time\":")
    buf.write_string_utf8(r.position_ms.to_string())
    buf.write_string_utf8(",\"type\":")
    buf.write_string_utf8(tp.to_string())
    buf.write_string_utf8(",\"color\":\"")
    buf.write_string_utf8(
      format_color_hex_with_opacity(r.color_rgb, r.opacity, true),
    )
    buf.write_string_utf8("\",\"fontSize\":")
    buf.write_string_utf8(fs.to_string())
    buf.write_string_utf8(",\"likes\":")
    buf.write_string_utf8(
      (if r.like_count >= 0 { r.like_count } else { 0 }).to_string(),
    )
    buf.write_string_utf8(",\"skinId\":\"0\",\"effect\":\"\",\"author\":")
    @model.write_json_escaped(buf, r.author)
    buf.write_string_utf8(
      ",\"authorType\":\"user\",\"isSelf\":false,\"canReport\":false,\"canBlock\":false,\"reportableTarget\":false}",
    )
  }
  buf.write_string_utf8("]}}")
  buf.to_bytes()
}

///|
pub fn export_danuni_v2_json(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=16 + n * 180)
  buf.write_byte(b'[')
  for i in 0..<n {
    if i > 0 {
      buf.write_byte(b',')
    }
    let r = records[i]
    let mode = match r.placement {
      @model.PLACEMENT_BOTTOM => 1
      @model.PLACEMENT_TOP => 2
      @model.PLACEMENT_SCROLL_LTR => 3
      _ => 0
    }
    let fs = if r.font_size > 0 {
      r.font_size
    } else {
      @model.DEFAULT_FONT_SIZE
    }
    let sender = if r.author.length() > 0 {
      "\{r.author}@danuni"
    } else {
      "anonymous@danuni"
    }
    buf.write_string_utf8("{\"SOID\":\"0@danuni\",\"progress\":")
    buf.write_string_utf8(r.position_ms.to_string())
    buf.write_string_utf8(",\"mode\":")
    buf.write_string_utf8(mode.to_string())
    buf.write_string_utf8(",\"fontsize\":")
    buf.write_string_utf8(fs.to_string())
    buf.write_string_utf8(",\"color\":")
    buf.write_string_utf8((r.color_rgb & 0xFFFFFFU).to_string())
    buf.write_string_utf8(",\"senderID\":")
    @model.write_json_escaped(buf, sender)
    buf.write_string_utf8(",\"content\":")
    @model.write_json_escaped(buf, r.text)
    if r.send_time > 0L {
      buf.write_string_utf8(",\"ctime\":\"")
      buf.write_string_utf8(format_unix_datetime(r.send_time, 0L, "T", "Z"))
      buf.write_byte(b'"')
    } else {
      buf.write_string_utf8(",\"ctime\":null")
    }
    buf.write_string_utf8(
      ",\"weight\":0,\"pool\":0,\"attr\":[],\"platform\":null,\"extra\":{},\"DMID\":",
    )
    @model.write_json_escaped(
      buf,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    buf.write_byte(b'}')
  }
  buf.write_byte(b']')
  buf.to_bytes()
}
