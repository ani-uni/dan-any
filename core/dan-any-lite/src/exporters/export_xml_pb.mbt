// Zero-protobuf Lite exporters for XML (3), PB/binpb (7), and generic-delimited (1).

///|
fn write_pos_sec_5(buf : Buffer, position_ms : UInt32) -> Unit {
  let sec = position_ms / 1000U
  let ms = position_ms % 1000U
  @model.write_u64_ascii(buf, sec.to_uint64())
  buf.write_byte(b'.')
  buf.write_byte((48U + ms / 100U).to_byte())
  buf.write_byte((48U + ms / 10U % 10U).to_byte())
  buf.write_byte((48U + ms % 10U).to_byte())
  buf.write_byte(b'0')
  buf.write_byte(b'0')
}

///|
fn format_hex6_upper(rgb : UInt32) -> String {
  let digits = "0123456789ABCDEF"
  let sb = StringBuilder()
  for shift in [20, 16, 12, 8, 4, 0] {
    let idx = ((rgb >> shift) & 0xFU).reinterpret_as_int()
    sb.write_char(digits[idx].to_int().unsafe_to_char())
  }
  sb.to_string()
}

///|
fn is_ascii_digits(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  for ch in s {
    let c = ch.to_int()
    if c < 48 || c > 57 {
      return false
    }
  }
  true
}

///|
pub fn export_bili_xml(
  records : Array[@model.LiteRecord],
  opts : @model.LiteExportOptions,
) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=256 + n * 96)
  buf.write_string_utf8("<?xml version=\"1.0\" encoding=\"UTF-8\"?><i>")
  buf.write_string_utf8(
    "<chatserver>chat.bilibili.com</chatserver><chatid>0</chatid><mission>0</mission><maxlimit>",
  )
  buf.write_string_utf8(n.to_string())
  buf.write_string_utf8(
    "</maxlimit><state>0</state><real_name>0</real_name><source>k-v</source>",
  )
  for i in 0..<n {
    let r = records[i]
    buf.write_string_utf8("<d p=\"")
    write_pos_sec_5(buf, r.position_ms)
    buf.write_byte(b',')
    let mode = match r.placement {
      @model.PLACEMENT_BOTTOM => b'4'
      @model.PLACEMENT_TOP => b'5'
      @model.PLACEMENT_SCROLL_LTR => b'6'
      _ => b'1'
    }
    buf.write_byte(mode)
    buf.write_byte(b',')
    let fs = if r.font_size > 0 {
      r.font_size
    } else {
      @model.DEFAULT_FONT_SIZE
    }
    @model.write_u64_ascii(buf, fs.to_uint64())
    buf.write_byte(b',')
    @model.write_u64_ascii(buf, (r.color_rgb & 0xFFFFFFU).to_uint64())
    buf.write_byte(b',')
    let st = if r.send_time > 0L {
      r.send_time.reinterpret_as_uint64()
    } else {
      0UL
    }
    @model.write_u64_ascii(buf, st)
    buf.write_string_utf8(",0,")
    if r.author.length() > 0 {
      @model.write_xml_attr_escaped(buf, r.author)
    } else {
      buf.write_byte(b'0')
    }
    buf.write_byte(b',')
    if r.id.length() > 0 && r.id != "0" {
      @model.write_xml_attr_escaped(buf, r.id)
    } else {
      @model.write_u64_ascii(buf, (i + 1).to_uint64())
    }
    if !opts.bili_xml_legacy_p8 {
      buf.write_string_utf8(",5")
    }
    buf.write_string_utf8("\">")
    @model.write_xml_escaped(buf, r.text)
    buf.write_string_utf8("</d>")
  }
  buf.write_string_utf8("</i>")
  buf.to_bytes()
}

///|
pub fn export_iqiyi_xml(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=512 + n * 240)
  buf.write_string_utf8(
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>0</int><list>",
  )
  for i in 0..<n {
    let r = records[i]
    let cid = if is_ascii_digits(r.id) && r.id.length() >= 13 {
      r.id
    } else if r.send_time > 0L {
      let ms = r.send_time * 1000L
      let seq = (i + 1).to_string()
      let pad = if seq.length() < 6 {
        "000000"[seq.length():].to_owned() + seq
      } else {
        seq
      }
      "\{ms}\{pad}"
    } else if r.id.length() > 0 {
      r.id
    } else {
      (i + 1).to_string()
    }
    let ct = match r.placement {
      @model.PLACEMENT_TOP => "100"
      @model.PLACEMENT_BOTTOM => "200"
      _ => "0"
    }
    let like_s = if r.like_count >= 0 { r.like_count.to_string() } else { "0" }
    let add_ms = if r.send_time > 0L {
      (r.send_time * 1000L).to_string()
    } else {
      "0"
    }
    buf.write_string_utf8("<bulletInfo><contentId>")
    @model.write_xml_escaped(buf, cid)
    buf.write_string_utf8("</contentId><content>")
    @model.write_xml_escaped(buf, r.text)
    buf.write_string_utf8("</content><parentId>0</parentId><showTime>")
    @model.write_u64_ascii(buf, (r.position_ms / 1000U).to_uint64())
    buf.write_string_utf8("</showTime><font>14</font><color>")
    buf.write_string_utf8(@model.format_hex6(r.color_rgb))
    buf.write_string_utf8(
      "</color><opacity>5</opacity><position>0</position><contentType>",
    )
    buf.write_string_utf8(ct)
    buf.write_string_utf8("</contentType><likeCount>")
    buf.write_string_utf8(like_s)
    buf.write_string_utf8(
      "</likeCount><plusCount>0</plusCount><dissCount>0</dissCount><userInfo><uid>",
    )
    @model.write_xml_escaped(buf, r.author)
    buf.write_string_utf8("</uid></userInfo><addTime>")
    buf.write_string_utf8(add_ms)
    buf.write_string_utf8("</addTime></bulletInfo>")
  }
  buf.write_string_utf8("</list></entry></data><sum>")
  buf.write_string_utf8(n.to_string())
  buf.write_string_utf8("</sum><validSum>")
  buf.write_string_utf8(n.to_string())
  buf.write_string_utf8(
    "</validSum><duration>0</duration><ts>0</ts><makeVersion>106</makeVersion></danmu>",
  )
  buf.to_bytes()
}

///|
pub fn export_tucao_xml(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=128 + n * 80)
  buf.write_string_utf8("<?xml version=\"1.0\" encoding=\"utf-8\"?><i>\n")
  for r in records {
    let mode = match r.placement {
      @model.PLACEMENT_TOP => 2
      @model.PLACEMENT_BOTTOM => 3
      @model.PLACEMENT_SCROLL_LTR => 6
      _ => 1
    }
    let fs = if r.font_size > 0 {
      r.font_size
    } else {
      @model.DEFAULT_FONT_SIZE
    }
    buf.write_string_utf8("<d p='")
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_byte(b',')
    buf.write_string_utf8(mode.to_string())
    buf.write_byte(b',')
    buf.write_string_utf8(fs.to_string())
    buf.write_byte(b',')
    buf.write_string_utf8((r.color_rgb & 0xFFFFFFU).to_string())
    buf.write_byte(b',')
    buf.write_string_utf8(
      (if r.send_time > 0L { r.send_time } else { 0L }).to_string(),
    )
    buf.write_string_utf8("'>")
    @model.write_xml_escaped(buf, r.text)
    buf.write_string_utf8("</d>\n")
  }
  buf.write_string_utf8("</i>")
  buf.to_bytes()
}

///|
pub fn export_bili_pb(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let out = Buffer(capacity=n * 56)
  for i in 0..<n {
    let r = records[i]
    let elem = Buffer(capacity=48)
    let id_num = if is_ascii_digits(r.id) {
      @model.parse_i64_str(r.id)
    } else {
      (i + 1).to_int64()
    }
    if id_num > 0L {
      @scan.pb_write_u64(elem, 1, id_num.reinterpret_as_uint64())
    }
    @scan.pb_write_u64(elem, 2, r.position_ms.to_uint64())
    let mode = match r.placement {
      @model.PLACEMENT_BOTTOM => 4
      @model.PLACEMENT_TOP => 5
      @model.PLACEMENT_SCROLL_LTR => 6
      _ => 1
    }
    @scan.pb_write_i32(elem, 3, mode)
    @scan.pb_write_i32(
      elem,
      4,
      if r.font_size > 0 {
        r.font_size
      } else {
        @model.DEFAULT_FONT_SIZE
      },
    )
    @scan.pb_write_u64(elem, 5, (r.color_rgb & 0xFFFFFFU).to_uint64())
    if r.author.length() > 0 {
      @scan.pb_write_str(elem, 6, r.author)
    }
    @scan.pb_write_str(elem, 7, r.text)
    if r.send_time > 0L {
      @scan.pb_write_u64(elem, 8, r.send_time.reinterpret_as_uint64())
    }
    let id_str = if r.id.length() > 0 { r.id } else { id_num.to_string() }
    @scan.pb_write_str(elem, 12, id_str)
    if r.like_count >= 0 {
      @scan.pb_write_u64(
        elem,
        15,
        r.like_count.to_int64().reinterpret_as_uint64(),
      )
    }
    @scan.pb_write_bytes(out, 1, elem.to_bytes())
  }
  out.to_bytes()
}

///|
pub fn export_iqiyi_pb(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let out = Buffer(capacity=128 + n * 100)
  @scan.pb_write_str(out, 1, "A00000")
  @scan.pb_write_str(out, 2, n.to_string())
  @scan.pb_write_str(out, 3, n.to_string())
  let entry = Buffer(capacity=n * 96)
  @scan.pb_write_str(entry, 1, "0")
  for i in 0..<n {
    let r = records[i]
    let bullet = Buffer(capacity=80)
    let cid = if r.id.length() > 0 {
      r.id
    } else {
      (1000000000000000000L + i.to_int64() + 1L).to_string()
    }
    @scan.pb_write_str(bullet, 1, cid)
    @scan.pb_write_str(bullet, 2, r.text)
    @scan.pb_write_str(bullet, 6, (r.position_ms / 1000U).to_string())
    @scan.pb_write_str(bullet, 8, @model.format_hex6(r.color_rgb))
    let ct = match r.placement {
      @model.PLACEMENT_TOP => "100"
      @model.PLACEMENT_BOTTOM => "200"
      _ => "0"
    }
    @scan.pb_write_str(bullet, 12, ct)
    if r.like_count >= 0 {
      @scan.pb_write_str(bullet, 14, r.like_count.to_string())
    }
    if r.author.length() > 0 {
      let ui = Buffer(capacity=24)
      @scan.pb_write_str(ui, 2, r.author)
      @scan.pb_write_bytes(bullet, 17, ui.to_bytes())
    }
    if r.send_time > 0L {
      @scan.pb_write_str(bullet, 60, (r.send_time * 1000L).to_string())
    }
    if r.grad_end_rgb >= 0 {
      let ci = "{\"type\":1,\"details\":\"[\\\"\{@model.format_hex6(r.color_rgb)}\\\",\\\"\{@model.format_hex6(r.grad_end_rgb.reinterpret_as_uint())}\\\"]\"}"
      @scan.pb_write_str(bullet, 63, ci)
    }
    @scan.pb_write_bytes(entry, 2, bullet.to_bytes())
  }
  @scan.pb_write_bytes(out, 6, entry.to_bytes())
  out.to_bytes()
}

///|
pub fn export_tencent_pb(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let out = Buffer(capacity=n * 80)
  for i in 0..<n {
    let r = records[i]
    let c = Buffer(capacity=72)
    let id_num = if is_ascii_digits(r.id) {
      @model.parse_i64_str(r.id)
    } else {
      (i + 1).to_int64()
    }
    if id_num > 0L {
      @scan.pb_write_u64(c, 1, id_num.reinterpret_as_uint64())
    }
    @scan.pb_write_str(c, 3, r.text)
    @scan.pb_write_u64(c, 8, r.position_ms.to_uint64())
    if r.like_count >= 0 {
      @scan.pb_write_u64(c, 9, r.like_count.to_int64().reinterpret_as_uint64())
    }
    if r.send_time > 0L {
      @scan.pb_write_u64(c, 10, r.send_time.reinterpret_as_uint64())
    } else {
      @scan.pb_write_u64(c, 10, (-1L).reinterpret_as_uint64())
    }
    if r.color_rgb != @model.COLOR_WHITE || r.grad_end_rgb >= 0 {
      let c0 = @model.format_hex6(r.color_rgb)
      let c1 = if r.grad_end_rgb >= 0 {
        @model.format_hex6(r.grad_end_rgb.reinterpret_as_uint())
      } else {
        c0
      }
      let cs = "{\"color\":\"ffffff\",\"gradient_colors\":[\"\{c0}\",\"\{c1}\"],\"position\":1}"
      @scan.pb_write_str(c, 31, cs)
    }
    if r.author.length() > 0 {
      @scan.pb_write_str(c, 40, r.author)
    }
    if r.placement == @model.PLACEMENT_TOP {
      @scan.pb_write_i32(c, 43, 1)
    }
    @scan.pb_write_bytes(out, 1, c.to_bytes())
  }
  out.to_bytes()
}

///|
pub fn export_xigua_pb(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let out = Buffer(capacity=n * 64)
  for i in 0..<n {
    let r = records[i]
    let d = Buffer(capacity=56)
    let id_num = if is_ascii_digits(r.id) {
      @model.parse_i64_str(r.id)
    } else {
      (i + 1).to_int64()
    }
    if id_num > 0L {
      @scan.pb_write_u64(d, 1, id_num.reinterpret_as_uint64())
    }
    @scan.pb_write_str(d, 3, r.text)
    @scan.pb_write_u64(d, 4, r.position_ms.to_uint64())
    if r.like_count >= 0 {
      @scan.pb_write_u64(d, 5, r.like_count.to_int64().reinterpret_as_uint64())
    }
    if r.author.length() > 0 {
      let ui = Buffer(capacity=20)
      if is_ascii_digits(r.author) {
        @scan.pb_write_u64(
          ui,
          1,
          @model.parse_i64_str(r.author).reinterpret_as_uint64(),
        )
      } else {
        @scan.pb_write_str(ui, 2, r.author)
      }
      @scan.pb_write_bytes(d, 8, ui.to_bytes())
    }
    @scan.pb_write_str(d, 10, "0x\{@model.format_hex6(r.color_rgb)}")
    if r.grad_end_rgb >= 0 {
      @scan.pb_write_str(d, 20, "0x\{@model.format_hex6(r.color_rgb)}")
      @scan.pb_write_str(
        d,
        20,
        "0x\{@model.format_hex6(r.grad_end_rgb.reinterpret_as_uint())}",
      )
    }
    @scan.pb_write_bytes(out, 1, d.to_bytes())
  }
  out.to_bytes()
}

///|
pub fn export_danuni_v2_pb(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let out = Buffer(capacity=n * 64)
  for i in 0..<n {
    let r = records[i]
    let d = Buffer(capacity=56)
    @scan.pb_write_str(d, 1, "0@danuni")
    @scan.pb_write_str(
      d,
      2,
      if r.id.length() > 0 {
        r.id
      } else {
        (i + 1).to_string()
      },
    )
    @scan.pb_write_u64(d, 3, r.position_ms.to_uint64())
    let mode = match r.placement {
      @model.PLACEMENT_BOTTOM => 1
      @model.PLACEMENT_TOP => 2
      @model.PLACEMENT_SCROLL_LTR => 3
      _ => 0
    }
    if mode != 0 {
      @scan.pb_write_i32(d, 4, mode)
    }
    @scan.pb_write_i32(
      d,
      5,
      if r.font_size > 0 {
        r.font_size
      } else {
        @model.DEFAULT_FONT_SIZE
      },
    )
    @scan.pb_write_u64(d, 6, (r.color_rgb & 0xFFFFFFU).to_uint64())
    let sender = if r.author.length() > 0 {
      "\{r.author}@danuni"
    } else {
      "anonymous@danuni"
    }
    @scan.pb_write_str(d, 7, sender)
    @scan.pb_write_str(d, 8, r.text)
    if r.send_time > 0L {
      let ts = Buffer(capacity=12)
      @scan.pb_write_u64(ts, 1, r.send_time.reinterpret_as_uint64())
      @scan.pb_write_bytes(d, 9, ts.to_bytes())
    }
    @scan.pb_write_bytes(out, 1, d.to_bytes())
  }
  out.to_bytes()
}

///|
pub fn export_danuni_v3_bundle(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let out = Buffer(capacity=64 + n * 88)
  for i in 0..<n {
    let r = records[i]
    let dm = Buffer(capacity=64)
    // 1: DanmakuTime { 1: position_ms }
    let tm = Buffer(capacity=8)
    @scan.pb_write_u64(tm, 1, r.position_ms.to_uint64())
    @scan.pb_write_bytes(dm, 1, tm.to_bytes())
    // 2: Author { 1: Identifier { 1: "lite", 2: author } }
    if r.author.length() > 0 {
      let ident = Buffer(capacity=24)
      @scan.pb_write_str(ident, 1, "lite")
      @scan.pb_write_str(ident, 2, r.author)
      let au = Buffer(capacity=28)
      @scan.pb_write_bytes(au, 1, ident.to_bytes())
      @scan.pb_write_bytes(dm, 2, au.to_bytes())
    }
    // 4: Appearance { 1: placement, 2: FontStyle }
    let app = Buffer(capacity=32)
    @scan.pb_write_i32(app, 1, r.placement)
    let font = Buffer(capacity=24)
    @scan.pb_write_u64(
      font,
      1,
      (if r.font_size > 0 { r.font_size } else { @model.DEFAULT_FONT_SIZE }).to_uint64(),
    )
    let argb = 0xFF000000U | (r.color_rgb & 0xFFFFFFU)
    @scan.pb_write_u64(font, 2, argb.to_uint64())
    if r.opacity >= 0 {
      @scan.pb_write_u64(font, 3, r.opacity.to_uint64())
    }
    if r.grad_end_rgb >= 0 {
      let grad = Buffer(capacity=24)
      let s0 = Buffer(capacity=8)
      @scan.pb_write_u64(s0, 1, argb.to_uint64())
      @scan.pb_write_bytes(grad, 1, s0.to_bytes())
      let s1 = Buffer(capacity=8)
      @scan.pb_write_u64(
        s1,
        1,
        (0xFF000000U | (r.grad_end_rgb.reinterpret_as_uint() & 0xFFFFFFU)).to_uint64(),
      )
      @scan.pb_write_bytes(grad, 1, s1.to_bytes())
      @scan.pb_write_bytes(font, 5, grad.to_bytes())
    }
    @scan.pb_write_bytes(app, 2, font.to_bytes())
    @scan.pb_write_bytes(dm, 4, app.to_bytes())
    // 5: DanmakuContent { 1: text }
    let ct = Buffer(capacity=r.text.length() * 2 + 8)
    @scan.pb_write_str(ct, 1, r.text)
    @scan.pb_write_bytes(dm, 5, ct.to_bytes())
    // 6: send_time Timestamp
    if r.send_time > 0L {
      let ts = Buffer(capacity=12)
      @scan.pb_write_u64(ts, 1, r.send_time.reinterpret_as_uint64())
      @scan.pb_write_bytes(dm, 6, ts.to_bytes())
    }
    let dm_bytes = dm.to_bytes()
    // 3: Digest { 1: "fnv1a64", 2: 8-byte hash } (lightweight non-empty digest passing v3 validation)
    let mut h : UInt64 = 14695981039346656037UL
    for k in 0..<dm_bytes.length() {
      h = (h ^ dm_bytes[k].to_int().to_uint64()) * 1099511628211UL
    }
    let h_buf = Buffer(capacity=8)
    for shift in [0, 8, 16, 24, 32, 40, 48, 56] {
      h_buf.write_byte(((h >> shift) & 0xFFUL).to_byte())
    }
    let dig = Buffer(capacity=20)
    @scan.pb_write_str(dig, 1, "fnv1a64")
    @scan.pb_write_bytes(dig, 2, h_buf.to_bytes())
    let rec = Buffer(capacity=100)
    @scan.pb_write_str(
      rec,
      1,
      if r.id.length() > 0 {
        r.id
      } else {
        "lite-\{i + 1}"
      },
    )
    @scan.pb_write_bytes(rec, 2, dm_bytes)
    @scan.pb_write_bytes(rec, 3, dig.to_bytes())
    @scan.pb_write_bytes(out, 1, rec.to_bytes())
  }
  // 8: BundleHeader { 1: format_version = 1 }
  let hdr = Buffer(capacity=8)
  @scan.pb_write_u64(hdr, 1, 1UL)
  @scan.pb_write_bytes(out, 8, hdr.to_bytes())
  out.to_bytes()
}

///|
pub fn export_generic_delimited(records : Array[@model.LiteRecord]) -> Bytes {
  let n = records.length()
  let buf = Buffer(capacity=n * 32)
  for r in records {
    if r.text.length() == 0 {
      continue
    }
    @model.write_pos_sec_3(buf, r.position_ms)
    buf.write_byte(b',')
    for ch in r.text {
      if ch == '\r' || ch == '\n' {
        buf.write_byte(b' ')
      } else {
        @model.write_utf8_codepoint(buf, ch.to_int())
      }
    }
    buf.write_byte(b'\n')
  }
  buf.to_bytes()
}
