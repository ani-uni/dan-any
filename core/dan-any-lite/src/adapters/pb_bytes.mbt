// Single-pass zero-allocation Protobuf wire scanners for all 7 PB/binpb adapters.
// Platforms: bili-pb (+ bili-pb-bstar), bili-pb-command, iqiyi-pb, tencent-pb, xigua-pb, danuni-v2-pb, danuni-v3-bundle.

///|
fn parse_bili_elem_pb(
  b : Bytes,
  start : Int32,
  end : Int32,
) -> @model.LiteRecord? {
  let mut id_num = 0L
  let mut id_str = ""
  let mut pos_ms = 0U
  let mut placement = @model.PLACEMENT_SCROLL_RTL
  let mut font_size = @model.DEFAULT_FONT_SIZE
  // Proto3 omits the zero value (black); match Full DmElem.color.
  let mut color_rgb = 0U
  let mut flags = 0U
  let mut author = ""
  let mut text = ""
  let mut send_time = 0L
  let mut like_count = -1
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      id_num = v.reinterpret_as_int64()
      i = nx
    } else if field == 2 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      if iv >= 0L {
        pos_ms = iv.to_int().reinterpret_as_uint()
      }
      i = nx
    } else if field == 3 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      placement = @model.bili_mode_to_lite_mode(v.to_int())
      flags = @model.bili_native_flags(v.to_int())
      i = nx
    } else if field == 4 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let fs = v.to_int()
      if fs > 0 {
        font_size = fs
      }
      i = nx
    } else if field == 5 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      color_rgb = (v & 0xFFFFFFUL).to_uint()
      i = nx
    } else if field == 6 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        author = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 7 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        text = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 8 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let st = v.reinterpret_as_int64()
      if st > 0L {
        send_time = st
      }
      i = nx
    } else if field == 12 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        id_str = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 15 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      like_count = v.reinterpret_as_int64().to_int()
      i = nx
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  let id = if id_str.length() > 0 && id_str != "0" {
    id_str
  } else if id_num != 0L {
    id_num.to_string()
  } else {
    ""
  }
  Some(
    @model.LiteRecord::new(
      id~,
      position_ms=pos_ms,
      placement~,
      color_rgb~,
      flags~,
      like_count~,
      font_size~,
      send_time~,
      author~,
      text~,
    ),
  )
}

///|
pub fn parse_bili_pb_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i < n {
    let (tag, p1) = @scan.pb_read_varint(b, i, n)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, n)
      let e = p2 + len.to_int()
      if e <= n && e >= p2 {
        match parse_bili_elem_pb(b, p2, e) {
          Some(r) => out.push(r)
          None => ()
        }
        i = e
      } else {
        break
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, n)
    }
  }
  out
}

///|
fn parse_bili_command_dm_pb(
  b : Bytes,
  start : Int32,
  end : Int32,
) -> @model.LiteRecord? {
  let mut id_num = 0L
  let mut id_str = ""
  let mut author = ""
  let mut text = ""
  let mut pos_ms = 0U
  let mut send_time = 0L
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      id_num = v.reinterpret_as_int64()
      i = nx
    } else if field == 3 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let mv = v.reinterpret_as_int64()
      if mv != 0L {
        author = mv.to_string()
      }
      i = nx
    } else if field == 5 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        text = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 6 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      if iv >= 0L {
        pos_ms = iv.to_int().reinterpret_as_uint()
      }
      i = nx
    } else if field == 7 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        send_time = parse_beijing_datetime(@model.decode_utf8_lossy(b, p2, e))
        i = e
      } else {
        i = end
      }
    } else if field == 10 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        id_str = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  let id = if id_str.length() > 0 && id_str != "0" {
    id_str
  } else if id_num != 0L {
    id_num.to_string()
  } else {
    ""
  }
  Some(
    @model.LiteRecord::new(id~, position_ms=pos_ms, send_time~, author~, text~),
  )
}

///|
pub fn parse_bili_pb_command_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i < n {
    let (tag, p1) = @scan.pb_read_varint(b, i, n)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 9 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, n)
      let e = p2 + len.to_int()
      if e <= n && e >= p2 {
        match parse_bili_command_dm_pb(b, p2, e) {
          Some(r) => out.push(r)
          None => ()
        }
        i = e
      } else {
        break
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, n)
    }
  }
  out
}

///|
pub fn parse_iqiyi_color_info(s : String) -> (Int32, Int32) {
  if s.length() == 0 {
    return (-1, -1)
  }
  let b = @utf8.encode(s)
  let n = b.length()
  let mut grad_type = 0
  let mut details = ""
  let _ = @scan.for_each_obj_field(b, 0, fn(ks, ke, vp) {
    if @scan.key_eq(b, ks, ke, "type") {
      let (v, nx) = @scan.read_json_i64(b, vp, n)
      grad_type = v.to_int()
      nx
    } else if @scan.key_eq(b, ks, ke, "details") {
      let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
      details = v
      nx
    } else {
      @scan.skip_json_val(b, vp, n)
    }
  })
  if grad_type != 1 || details.length() == 0 {
    return (-1, -1)
  }
  let db = @utf8.encode(details)
  let dn = db.length()
  let mut c0 = -1
  let mut c_last = -1
  let mut i = 0
  while i < dn {
    let ch = db[i]
    if ch == b'[' ||
      ch == b']' ||
      ch == b',' ||
      ch == b'"' ||
      ch == b' ' ||
      ch == b'\t' {
      i += 1
      continue
    }
    let s0 = i
    while i < dn &&
          db[i] != b',' &&
          db[i] != b']' &&
          db[i] != b'"' &&
          db[i] != b' ' {
      i += 1
    }
    let h = @model.parse_hex_rgb_bytes(db, s0, i)
    if h >= 0 {
      if c0 < 0 {
        c0 = h
      } else {
        c_last = h
      }
    }
  }
  let end = if c0 >= 0 && c_last >= 0 && c0 != c_last { c_last } else { -1 }
  (c0, end)
}

///|
pub fn iqiyi_content_type_to_mode(ct : Int32) -> Int32 {
  match ct {
    100 | 108 => @model.PLACEMENT_TOP
    200 | 208 => @model.PLACEMENT_BOTTOM
    _ => @model.PLACEMENT_SCROLL_RTL
  }
}

///|
fn parse_iqiyi_user_uid_pb(b : Bytes, start : Int32, end : Int32) -> String {
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 2 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        return @model.decode_utf8_lossy(b, p2, e)
      }
      return ""
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  ""
}

///|
fn parse_iqiyi_bullet_pb(
  b : Bytes,
  start : Int32,
  end : Int32,
) -> @model.LiteRecord? {
  let mut id = ""
  let mut text = ""
  let mut pos_ms = 0U
  let mut color_rgb = @model.COLOR_WHITE
  let mut grad_end_rgb = -1
  let mut placement = @model.PLACEMENT_SCROLL_RTL
  let mut like_count = -1
  let mut author = ""
  let mut send_time = 0L
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e > end || e < p2 {
        break
      }
      if field == 1 {
        id = @model.decode_utf8_lossy(b, p2, e)
      } else if field == 2 {
        text = @model.decode_utf8_lossy(b, p2, e)
      } else if field == 6 {
        pos_ms = @model.parse_sec_bytes_to_ms(b, p2, e)
      } else if field == 8 {
        let h = @model.parse_hex_rgb_bytes(b, p2, e)
        if h >= 0 {
          color_rgb = h.reinterpret_as_uint()
        }
      } else if field == 12 {
        placement = iqiyi_content_type_to_mode(
          @model.parse_i64_bytes(b, p2, e).to_int(),
        )
      } else if field == 14 {
        if e > p2 {
          like_count = @model.parse_i64_bytes(b, p2, e).to_int()
        }
      } else if field == 17 {
        author = parse_iqiyi_user_uid_pb(b, p2, e)
      } else if field == 60 {
        let raw = @model.parse_i64_bytes(b, p2, e)
        send_time = if raw > 100000000000L {
          raw / 1000L
        } else if raw > 0L {
          raw
        } else {
          0L
        }
      } else if field == 63 {
        let (c0, c1) = parse_iqiyi_color_info(
          @model.decode_utf8_lossy(b, p2, e),
        )
        if c0 >= 0 {
          color_rgb = c0.reinterpret_as_uint()
          grad_end_rgb = c1
        }
      }
      i = e
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  if text.length() == 0 {
    return None
  }
  Some(
    @model.LiteRecord::new(
      id~,
      position_ms=pos_ms,
      placement~,
      color_rgb~,
      grad_end_rgb~,
      like_count~,
      send_time~,
      author~,
      text~,
    ),
  )
}

///|
pub fn parse_iqiyi_pb_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i < n {
    let (tag, p1) = @scan.pb_read_varint(b, i, n)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 6 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, n)
      let e = p2 + len.to_int()
      if e <= n && e >= p2 {
        let mut j = p2
        while j < e {
          let (etag, ep1) = @scan.pb_read_varint(b, j, e)
          let ef = (etag >> 3).to_int()
          let ewt = (etag & 7UL).to_int()
          if ef == 2 && ewt == 2 {
            let (blen, ep2) = @scan.pb_read_varint(b, ep1, e)
            let be = ep2 + blen.to_int()
            if be <= e && be >= ep2 {
              match parse_iqiyi_bullet_pb(b, ep2, be) {
                Some(r) => out.push(r)
                None => ()
              }
              j = be
            } else {
              break
            }
          } else {
            j = @scan.pb_skip_field(b, ewt, ep1, e)
          }
        }
        i = e
      } else {
        break
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, n)
    }
  }
  out
}

///|
fn parse_tencent_colors_pb(
  b : Bytes,
  start : Int32,
  end : Int32,
) -> (Int32, Int32) {
  let mut c0 = -1
  let mut c1 = -1
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        let h = @model.parse_hex_rgb_bytes(b, p2, e)
        if h >= 0 {
          if c0 < 0 {
            c0 = h
          } else if c1 < 0 {
            c1 = h
          }
        }
        i = e
      } else {
        break
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  let end_c = if c0 >= 0 && c1 >= 0 && c0 != c1 { c1 } else { -1 }
  (c0, end_c)
}

///|
fn parse_tencent_comment_pb(
  b : Bytes,
  start : Int32,
  end : Int32,
) -> @model.LiteRecord? {
  let mut id = ""
  let mut text = ""
  let mut uin = ""
  let mut vuid = ""
  let mut pos_ms = 0U
  let mut like_count = -1
  let mut send_time = 0L
  let mut placement = @model.PLACEMENT_SCROLL_RTL
  let mut color_rgb = @model.COLOR_WHITE
  let mut grad_end_rgb = -1
  let mut color_set = false
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      if iv != 0L {
        id = iv.to_string()
      }
      i = nx
    } else if field == 3 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        text = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 4 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      if iv != 0L {
        uin = iv.to_string()
      }
      i = nx
    } else if field == 8 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      if iv >= 0L {
        pos_ms = iv.to_int().reinterpret_as_uint()
      }
      i = nx
    } else if field == 9 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      like_count = v.reinterpret_as_int64().to_int()
      i = nx
    } else if field == 10 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      if iv > 0L {
        send_time = iv
      }
      i = nx
    } else if field == 31 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        let cs = @model.decode_utf8_lossy(b, p2, e)
        if cs.length() > 0 {
          let (c, ge) = parse_tencent_content_style(cs)
          color_rgb = c
          grad_end_rgb = ge
          color_set = true
        }
        i = e
      } else {
        i = end
      }
    } else if field == 40 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        vuid = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 43 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      if v.to_int() == 1 {
        placement = @model.PLACEMENT_TOP
      }
      i = nx
    } else if field == 53 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        if !color_set {
          let (c0, c1) = parse_tencent_colors_pb(b, p2, e)
          if c0 >= 0 {
            color_rgb = c0.reinterpret_as_uint()
            grad_end_rgb = c1
            color_set = true
          }
        }
        i = e
      } else {
        i = end
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  if text.length() == 0 {
    return None
  }
  let author = if vuid.length() > 0 && vuid != "0" { vuid } else { uin }
  Some(
    @model.LiteRecord::new(
      id~,
      position_ms=pos_ms,
      placement~,
      color_rgb~,
      grad_end_rgb~,
      like_count~,
      send_time~,
      author~,
      text~,
    ),
  )
}

///|
pub fn parse_tencent_pb_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i < n {
    let (tag, p1) = @scan.pb_read_varint(b, i, n)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, n)
      let e = p2 + len.to_int()
      if e <= n && e >= p2 {
        match parse_tencent_comment_pb(b, p2, e) {
          Some(r) => out.push(r)
          None => ()
        }
        i = e
      } else {
        break
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, n)
    }
  }
  out
}

///|
fn parse_xigua_user_id_pb(b : Bytes, start : Int32, end : Int32) -> String {
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 0 {
      let (v, _) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      return if iv != 0L { iv.to_string() } else { "" }
    } else if field == 1 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        return @model.decode_utf8_lossy(b, p2, e)
      }
      return ""
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  ""
}

///|
fn parse_xigua_item_pb(
  b : Bytes,
  start : Int32,
  end : Int32,
) -> @model.LiteRecord? {
  let mut id = ""
  let mut text = ""
  let mut pos_ms = 0U
  let mut like_count = -1
  let mut author = ""
  let mut color_set = false
  let mut color_rgb = @model.COLOR_WHITE
  let mut g0 = -1
  let mut g_last = -1
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      if iv != 0L {
        id = iv.to_string()
      }
      i = nx
    } else if field == 3 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        text = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 4 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      if iv >= 0L {
        pos_ms = iv.to_int().reinterpret_as_uint()
      }
      i = nx
    } else if field == 5 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      like_count = v.reinterpret_as_int64().to_int()
      i = nx
    } else if field == 8 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        author = parse_xigua_user_id_pb(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 10 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        let h = @model.parse_hex_rgb_bytes(b, p2, e)
        if h >= 0 {
          color_rgb = h.reinterpret_as_uint()
          color_set = true
        }
        i = e
      } else {
        i = end
      }
    } else if field == 20 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        let h = @model.parse_hex_rgb_bytes(b, p2, e)
        if h >= 0 {
          if g0 < 0 {
            g0 = h
          } else {
            g_last = h
          }
        }
        i = e
      } else {
        i = end
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  if text.trim().length() == 0 {
    return None
  }
  let primary = if color_set {
    color_rgb
  } else if g0 >= 0 {
    g0.reinterpret_as_uint()
  } else {
    @model.COLOR_WHITE
  }
  let grad_end_rgb = if g0 >= 0 && g_last >= 0 && g0 != g_last {
    g_last
  } else {
    -1
  }
  Some(
    @model.LiteRecord::new(
      id~,
      position_ms=pos_ms,
      color_rgb=primary,
      grad_end_rgb~,
      like_count~,
      author~,
      text~,
    ),
  )
}

///|
pub fn parse_xigua_pb_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i < n {
    let (tag, p1) = @scan.pb_read_varint(b, i, n)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, n)
      let e = p2 + len.to_int()
      if e <= n && e >= p2 {
        match parse_xigua_item_pb(b, p2, e) {
          Some(r) => out.push(r)
          None => ()
        }
        i = e
      } else {
        break
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, n)
    }
  }
  out
}

///|
fn parse_pb_timestamp_sec(b : Bytes, start : Int32, end : Int32) -> Int64 {
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 0 {
      let (v, _) = @scan.pb_read_varint(b, p1, end)
      return v.reinterpret_as_int64()
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  0L
}

///|
fn parse_danuni_v2_item_pb(
  b : Bytes,
  start : Int32,
  end : Int32,
) -> @model.LiteRecord? {
  let mut id = ""
  let mut pos_ms = 0U
  let mut placement = @model.PLACEMENT_SCROLL_RTL
  let mut font_size = @model.DEFAULT_FONT_SIZE
  let mut color_rgb = @model.COLOR_WHITE
  let mut author = ""
  let mut text = ""
  let mut send_time = 0L
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 2 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        id = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 3 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let iv = v.reinterpret_as_int64()
      if iv >= 0L {
        pos_ms = iv.to_int().reinterpret_as_uint()
      }
      i = nx
    } else if field == 4 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      placement = match v.to_int() {
        1 => @model.PLACEMENT_BOTTOM
        2 => @model.PLACEMENT_TOP
        3 => @model.PLACEMENT_SCROLL_LTR
        _ => @model.PLACEMENT_SCROLL_RTL
      }
      i = nx
    } else if field == 5 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      let fs = v.to_int()
      if fs > 0 {
        font_size = fs
      }
      i = nx
    } else if field == 6 && wt == 0 {
      let (v, nx) = @scan.pb_read_varint(b, p1, end)
      color_rgb = (v & 0xFFFFFFUL).to_uint()
      i = nx
    } else if field == 7 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        author = parse_danuni_id_part(@model.decode_utf8_lossy(b, p2, e))
        i = e
      } else {
        i = end
      }
    } else if field == 8 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        text = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 9 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        send_time = parse_pb_timestamp_sec(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  Some(
    @model.LiteRecord::new(
      id~,
      position_ms=pos_ms,
      placement~,
      color_rgb~,
      font_size~,
      send_time~,
      author~,
      text~,
    ),
  )
}

///|
pub fn parse_danuni_v2_pb_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i < n {
    let (tag, p1) = @scan.pb_read_varint(b, i, n)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, n)
      let e = p2 + len.to_int()
      if e <= n && e >= p2 {
        match parse_danuni_v2_item_pb(b, p2, e) {
          Some(r) => out.push(r)
          None => ()
        }
        i = e
      } else {
        break
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, n)
    }
  }
  out
}

///|
fn parse_v3_gradient_pb(
  b : Bytes,
  start : Int32,
  end : Int32,
) -> (Int32, Int32) {
  let mut c0 = -1
  let mut c_last = -1
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        let mut j = p2
        while j < e {
          let (stag, sp1) = @scan.pb_read_varint(b, j, e)
          let sf = (stag >> 3).to_int()
          let swt = (stag & 7UL).to_int()
          if sf == 1 && swt == 0 {
            let (v, nx) = @scan.pb_read_varint(b, sp1, e)
            let rgb = (v & 0xFFFFFFUL).to_int()
            if c0 < 0 {
              c0 = rgb
            } else {
              c_last = rgb
            }
            j = nx
          } else {
            j = @scan.pb_skip_field(b, swt, sp1, e)
          }
        }
        i = e
      } else {
        break
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  let end_c = if c0 >= 0 && c_last >= 0 && c0 != c_last { c_last } else { -1 }
  (c0, end_c)
}

///|
fn parse_v3_record_pb(
  b : Bytes,
  start : Int32,
  end : Int32,
) -> @model.LiteRecord? {
  let mut id = ""
  let mut pos_ms = 0U
  let mut placement = @model.PLACEMENT_SCROLL_RTL
  let mut color_rgb = @model.COLOR_WHITE
  let mut grad_end_rgb = -1
  let mut font_size = @model.DEFAULT_FONT_SIZE
  let mut opacity = -1
  let mut send_time = 0L
  let mut author = ""
  let mut text = ""
  let mut i = start
  while i < end {
    let (tag, p1) = @scan.pb_read_varint(b, i, end)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let e = p2 + len.to_int()
      if e <= end && e >= p2 {
        id = @model.decode_utf8_lossy(b, p2, e)
        i = e
      } else {
        i = end
      }
    } else if field == 2 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, end)
      let de = p2 + len.to_int()
      if de <= end && de >= p2 {
        let mut j = p2
        while j < de {
          let (dtag, dp1) = @scan.pb_read_varint(b, j, de)
          let df = (dtag >> 3).to_int()
          let dwt = (dtag & 7UL).to_int()
          if df == 1 && dwt == 2 {
            // DanmakuTime
            let (l, dp2) = @scan.pb_read_varint(b, dp1, de)
            let te = dp2 + l.to_int()
            if te <= de && te >= dp2 {
              let mut k = dp2
              while k < te {
                let (ttag, tp1) = @scan.pb_read_varint(b, k, te)
                if (ttag >> 3).to_int() == 1 && (ttag & 7UL).to_int() == 0 {
                  let (v, nx) = @scan.pb_read_varint(b, tp1, te)
                  pos_ms = v.to_uint()
                  k = nx
                } else {
                  k = @scan.pb_skip_field(b, (ttag & 7UL).to_int(), tp1, te)
                }
              }
              j = te
            } else {
              j = de
            }
          } else if df == 2 && dwt == 2 {
            // Author -> id(1) -> Identifier.id(2)
            let (l, dp2) = @scan.pb_read_varint(b, dp1, de)
            let ae = dp2 + l.to_int()
            if ae <= de && ae >= dp2 {
              let mut k = dp2
              while k < ae {
                let (atag, ap1) = @scan.pb_read_varint(b, k, ae)
                if (atag >> 3).to_int() == 1 && (atag & 7UL).to_int() == 2 {
                  let (il, ap2) = @scan.pb_read_varint(b, ap1, ae)
                  let ie = ap2 + il.to_int()
                  if ie <= ae && ie >= ap2 {
                    let mut m = ap2
                    while m < ie {
                      let (itag, ip1) = @scan.pb_read_varint(b, m, ie)
                      if (itag >> 3).to_int() == 2 && (itag & 7UL).to_int() == 2 {
                        let (sl, ip2) = @scan.pb_read_varint(b, ip1, ie)
                        let se = ip2 + sl.to_int()
                        if se <= ie && se >= ip2 {
                          author = @model.decode_utf8_lossy(b, ip2, se)
                        }
                        m = se
                      } else {
                        m = @scan.pb_skip_field(
                          b,
                          (itag & 7UL).to_int(),
                          ip1,
                          ie,
                        )
                      }
                    }
                    k = ie
                  } else {
                    k = ae
                  }
                } else {
                  k = @scan.pb_skip_field(b, (atag & 7UL).to_int(), ap1, ae)
                }
              }
              j = ae
            } else {
              j = de
            }
          } else if df == 4 && dwt == 2 {
            // Appearance: placement(1), font(2)
            let (l, dp2) = @scan.pb_read_varint(b, dp1, de)
            let ape = dp2 + l.to_int()
            if ape <= de && ape >= dp2 {
              let mut k = dp2
              while k < ape {
                let (atag, ap1) = @scan.pb_read_varint(b, k, ape)
                let af = (atag >> 3).to_int()
                let awt = (atag & 7UL).to_int()
                if af == 1 && awt == 0 {
                  let (v, nx) = @scan.pb_read_varint(b, ap1, ape)
                  placement = v.to_int()
                  k = nx
                } else if af == 2 && awt == 2 {
                  // FontStyle: size_px(1), color_argb(2), opacity(3), gradient(5)
                  let (fl, ap2) = @scan.pb_read_varint(b, ap1, ape)
                  let fe = ap2 + fl.to_int()
                  if fe <= ape && fe >= ap2 {
                    let mut m = ap2
                    while m < fe {
                      let (ftag, fp1) = @scan.pb_read_varint(b, m, fe)
                      let ff = (ftag >> 3).to_int()
                      let fwt = (ftag & 7UL).to_int()
                      if ff == 1 && fwt == 0 {
                        let (v, nx) = @scan.pb_read_varint(b, fp1, fe)
                        let fs = v.to_int()
                        if fs > 0 {
                          font_size = fs
                        }
                        m = nx
                      } else if ff == 2 && fwt == 0 {
                        let (v, nx) = @scan.pb_read_varint(b, fp1, fe)
                        color_rgb = (v & 0xFFFFFFUL).to_uint()
                        m = nx
                      } else if ff == 3 && fwt == 0 {
                        let (v, nx) = @scan.pb_read_varint(b, fp1, fe)
                        opacity = v.to_int()
                        m = nx
                      } else if ff == 5 && fwt == 2 {
                        let (gl, fp2) = @scan.pb_read_varint(b, fp1, fe)
                        let ge = fp2 + gl.to_int()
                        if ge <= fe && ge >= fp2 {
                          let (c0, c1) = parse_v3_gradient_pb(b, fp2, ge)
                          if c0 >= 0 && color_rgb == @model.COLOR_WHITE {
                            color_rgb = c0.reinterpret_as_uint()
                          }
                          grad_end_rgb = c1
                          m = ge
                        } else {
                          m = fe
                        }
                      } else {
                        m = @scan.pb_skip_field(b, fwt, fp1, fe)
                      }
                    }
                    k = fe
                  } else {
                    k = ape
                  }
                } else {
                  k = @scan.pb_skip_field(b, awt, ap1, ape)
                }
              }
              j = ape
            } else {
              j = de
            }
          } else if df == 5 && dwt == 2 {
            // DanmakuContent: text(1), rich_text(2), native(3)
            let (l, dp2) = @scan.pb_read_varint(b, dp1, de)
            let ce = dp2 + l.to_int()
            if ce <= de && ce >= dp2 {
              let mut k = dp2
              while k < ce {
                let (ctag, cp1) = @scan.pb_read_varint(b, k, ce)
                let cf = (ctag >> 3).to_int()
                let cwt = (ctag & 7UL).to_int()
                if (cf == 1 || cf == 3) && cwt == 2 {
                  let (sl, cp2) = @scan.pb_read_varint(b, cp1, ce)
                  let se = cp2 + sl.to_int()
                  if se <= ce && se >= cp2 {
                    text = @model.decode_utf8_lossy(b, cp2, se)
                    k = se
                  } else {
                    k = ce
                  }
                } else if cf == 2 && cwt == 2 {
                  // RichText -> blocks(1) -> text(1)
                  let (rl, cp2) = @scan.pb_read_varint(b, cp1, ce)
                  let re = cp2 + rl.to_int()
                  if re <= ce && re >= cp2 {
                    let sb = StringBuilder()
                    let mut m = cp2
                    while m < re {
                      let (rtag, rp1) = @scan.pb_read_varint(b, m, re)
                      if (rtag >> 3).to_int() == 1 && (rtag & 7UL).to_int() == 2 {
                        let (bl, rp2) = @scan.pb_read_varint(b, rp1, re)
                        let be = rp2 + bl.to_int()
                        if be <= re && be >= rp2 {
                          let mut q = rp2
                          while q < be {
                            let (btag, bp1) = @scan.pb_read_varint(b, q, be)
                            if (btag >> 3).to_int() == 1 &&
                              (btag & 7UL).to_int() == 2 {
                              let (tl, bp2) = @scan.pb_read_varint(b, bp1, be)
                              let te = bp2 + tl.to_int()
                              if te <= be && te >= bp2 {
                                sb.write_string(
                                  @model.decode_utf8_lossy(b, bp2, te),
                                )
                              }
                              q = te
                            } else {
                              q = @scan.pb_skip_field(
                                b,
                                (btag & 7UL).to_int(),
                                bp1,
                                be,
                              )
                            }
                          }
                          m = be
                        } else {
                          m = re
                        }
                      } else {
                        m = @scan.pb_skip_field(
                          b,
                          (rtag & 7UL).to_int(),
                          rp1,
                          re,
                        )
                      }
                    }
                    text = sb.to_string()
                    k = re
                  } else {
                    k = ce
                  }
                } else {
                  k = @scan.pb_skip_field(b, cwt, cp1, ce)
                }
              }
              j = ce
            } else {
              j = de
            }
          } else if df == 6 && dwt == 2 {
            let (l, dp2) = @scan.pb_read_varint(b, dp1, de)
            let se = dp2 + l.to_int()
            if se <= de && se >= dp2 {
              send_time = parse_pb_timestamp_sec(b, dp2, se)
              j = se
            } else {
              j = de
            }
          } else {
            j = @scan.pb_skip_field(b, dwt, dp1, de)
          }
        }
        i = de
      } else {
        i = end
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, end)
    }
  }
  Some(
    @model.LiteRecord::new(
      id~,
      position_ms=pos_ms,
      placement~,
      color_rgb~,
      grad_end_rgb~,
      font_size~,
      opacity~,
      send_time~,
      author~,
      text~,
    ),
  )
}

///|
pub fn parse_danuni_v3_bundle_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i < n {
    let (tag, p1) = @scan.pb_read_varint(b, i, n)
    let field = (tag >> 3).to_int()
    let wt = (tag & 7UL).to_int()
    if field == 1 && wt == 2 {
      let (len, p2) = @scan.pb_read_varint(b, p1, n)
      let e = p2 + len.to_int()
      if e <= n && e >= p2 {
        match parse_v3_record_pb(b, p2, e) {
          Some(r) => out.push(r)
          None => ()
        }
        i = e
      } else {
        break
      }
    } else {
      i = @scan.pb_skip_field(b, wt, p1, n)
    }
  }
  out
}
