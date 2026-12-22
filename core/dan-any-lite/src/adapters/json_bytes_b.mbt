// Zero-DOM UTF-8 JSON Lite parsers (Group B: remaining 12 JSON platforms).
// Platforms: xigua, baha, dplayer, artplayer, animeko, vod, 5dm, lanerc, jiongciyuan, dongmanguo, bili-json-up, danuni-v2-json.

///|
fn unwrap_data_obj_pos(
  b : Bytes,
  start : Int32,
  n : Int32,
  max_depth : Int32,
) -> Int32 {
  let mut cur = @scan.skip_ws(b, start, n)
  for _ in 0..<max_depth {
    if cur < 0 || cur >= n || b[cur] != b'{' {
      break
    }
    let next = @scan.find_obj_field(b, cur, n, "data")
    if next < 0 || next >= n || b[next] != b'{' {
      break
    }
    cur = next
  }
  cur
}

///|
pub fn parse_xigua_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.locate_array_path(b, ["data"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut color_set = false
    let mut color_rgb = @model.COLOR_WHITE
    let mut g0 = -1
    let mut g_last = -1
    let mut like_count = -1
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 4 && @scan.key_eq(b, ks, ke, "text") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 10 && @scan.key_eq(b, ks, ke, "danmaku_id") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 11 && @scan.key_eq(b, ks, ke, "offset_time") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v >= 0L {
          pos_ms = v.to_int().reinterpret_as_uint()
        }
        nx
      } else if klen == 10 && @scan.key_eq(b, ks, ke, "text_color") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        let h = @model.parse_hex_rgb_str(v)
        if h >= 0 {
          color_rgb = h.reinterpret_as_uint()
          color_set = true
        }
        nx
      } else if klen == 15 && @scan.key_eq(b, ks, ke, "gradient_colors") {
        let i = @scan.skip_ws(b, vp, n)
        if i < n && b[i] == b'[' {
          @scan.for_each_array_elem(b, i + 1, fn(ep) {
            let (sv, nx) = @scan.read_json_str_or_num(b, ep, n)
            let h = @model.parse_hex_rgb_str(sv)
            if h >= 0 {
              if g0 < 0 {
                g0 = h
              } else {
                g_last = h
              }
            }
            nx
          })
        }
        @scan.skip_json_val(b, vp, n)
      } else if klen == 10 && @scan.key_eq(b, ks, ke, "digg_count") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        like_count = v.to_int()
        nx
      } else if klen == 9 && @scan.key_eq(b, ks, ke, "user_info") {
        @scan.for_each_obj_field(b, vp, fn(uks, uke, uvp) {
          if @scan.key_eq(b, uks, uke, "user_id") {
            let (v, nx) = @scan.read_json_str_or_num(b, uvp, n)
            author = v
            nx
          } else {
            @scan.skip_json_val(b, uvp, n)
          }
        })
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.trim().length() > 0 {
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
      out.push(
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
    next
  })
  out
}

///|
pub fn parse_baha_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.locate_array_path(b, ["data", "danmu"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, ["danmu"])
  }
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut font_size = 24
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 4 && @scan.key_eq(b, ks, ke, "text") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "sn") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v > 0L {
          id = v.to_string()
        }
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "time") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        pos_ms = baha_position_ms(v)
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "position") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        placement = match v.to_int() {
          1 => @model.PLACEMENT_TOP
          2 => @model.PLACEMENT_BOTTOM
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "color") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        let h = @model.parse_hex_rgb_str(v)
        if h >= 0 {
          color_rgb = h.reinterpret_as_uint()
        }
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "size") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        font_size = parse_baha_size(v.to_int())
        nx
      } else if klen == 6 && @scan.key_eq(b, ks, ke, "userid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        author = v
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          font_size~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_dplayer_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.locate_array_path(b, ["data"])
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let i0 = @scan.skip_ws(b, pos, n)
    if i0 >= n || b[i0] != b'[' {
      return @scan.skip_json_val(b, pos, n)
    }
    let mut idx = 0
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut author = ""
    let mut text = ""
    @scan.for_each_array_elem(b, i0 + 1, fn(ep) {
      let nx = if idx == 0 {
        let (v, r) = @scan.read_json_sec_ms(b, ep, n)
        pos_ms = v
        r
      } else if idx == 1 {
        let (v, r) = @scan.read_json_i64(b, ep, n)
        placement = match v.to_int() {
          1 => @model.PLACEMENT_TOP
          2 => @model.PLACEMENT_BOTTOM
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        r
      } else if idx == 2 {
        let (v, r) = @scan.read_json_i64(b, ep, n)
        if v > 0L {
          color_rgb = v.to_int().reinterpret_as_uint() & 0xFFFFFFU
        }
        r
      } else if idx == 3 {
        let (v, r) = @scan.read_json_str_or_num(b, ep, n)
        author = v
        r
      } else if idx == 4 {
        let (v, r) = @scan.read_json_str_or_num(b, ep, n)
        text = v
        r
      } else {
        @scan.skip_json_val(b, ep, n)
      }
      idx += 1
      nx
    })
    if text.length() > 0 {
      out.push(
        @model.LiteRecord::new(
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          author~,
          text~,
        ),
      )
    }
    @scan.skip_json_val(b, i0, n)
  })
  out
}

///|
pub fn parse_artplayer_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.locate_array_path(b, ["danmuku"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut mode_raw = 0
    let mut color_rgb = @model.COLOR_WHITE
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 4 && @scan.key_eq(b, ks, ke, "text") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "id") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "time") {
        let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
        pos_ms = v
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "mode") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        mode_raw = v.to_int()
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "color") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        let h = @model.parse_hex_rgb_str(v)
        if h >= 0 {
          color_rgb = h.reinterpret_as_uint()
        }
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.trim().length() > 0 && mode_raw >= 0 && mode_raw <= 2 {
      let placement = match mode_raw {
        1 => @model.PLACEMENT_TOP
        2 => @model.PLACEMENT_BOTTOM
        _ => @model.PLACEMENT_SCROLL_RTL
      }
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_animeko_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.locate_array_path(b, ["danmakuList"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut author = ""
    let mut pos_ms = 0U
    let mut color_rgb = @model.COLOR_WHITE
    let mut text = ""
    let mut loc = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 2 && @scan.key_eq(b, ks, ke, "id") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "senderId") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        author = v
        nx
      } else if klen == 11 && @scan.key_eq(b, ks, ke, "danmakuInfo") {
        @scan.for_each_obj_field(b, vp, fn(iks, ike, ivp) {
          let iklen = ike - iks
          if iklen == 4 && @scan.key_eq(b, iks, ike, "text") {
            let (v, nx) = @scan.read_json_str_or_num(b, ivp, n)
            text = v
            nx
          } else if iklen == 8 && @scan.key_eq(b, iks, ike, "playTime") {
            let (v, nx) = @scan.read_json_i64(b, ivp, n)
            if v >= 0L {
              pos_ms = v.to_int().reinterpret_as_uint()
            }
            nx
          } else if iklen == 5 && @scan.key_eq(b, iks, ike, "color") {
            let (v, nx) = @scan.read_json_i64(b, ivp, n)
            if v >= 0L && v <= 0xFFFFFFL {
              color_rgb = v.to_int().reinterpret_as_uint()
            }
            nx
          } else if iklen == 8 && @scan.key_eq(b, iks, ike, "location") {
            let (v, nx) = @scan.read_json_str_or_num(b, ivp, n)
            loc = v
            nx
          } else {
            @scan.skip_json_val(b, ivp, n)
          }
        })
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    let valid_loc = loc == "TOP" || loc == "BOTTOM" || loc == "NORMAL"
    if text.trim().length() > 0 && valid_loc {
      let placement = match loc {
        "TOP" => @model.PLACEMENT_TOP
        "BOTTOM" => @model.PLACEMENT_BOTTOM
        _ => @model.PLACEMENT_SCROLL_RTL
      }
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_vod_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut danum = -1
  let dpos = @scan.find_obj_field(b, 0, n, "danum")
  if dpos >= 0 {
    let (v, _) = @scan.read_json_i64(b, dpos, n)
    danum = v.to_int()
  }
  if danum == 0 {
    return out
  }
  let arr = @scan.locate_array_path(b, ["danmuku"])
  if arr < 0 {
    return out
  }
  let raw_rows : Array[@model.LiteRecord] = []
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let i0 = @scan.skip_ws(b, pos, n)
    if i0 >= n || b[i0] != b'[' {
      return @scan.skip_json_val(b, pos, n)
    }
    let mut idx = 0
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut id = ""
    let mut text = ""
    let mut font_size = @model.DEFAULT_FONT_SIZE
    @scan.for_each_array_elem(b, i0 + 1, fn(ep) {
      let nx = if idx == 0 {
        let (v, r) = @scan.read_json_sec_ms(b, ep, n)
        pos_ms = v
        r
      } else if idx == 1 {
        let (v, r) = @scan.read_json_str_or_num(b, ep, n)
        placement = match v.trim().to_lower() {
          "top" => @model.PLACEMENT_TOP
          "bottom" => @model.PLACEMENT_BOTTOM
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        r
      } else if idx == 2 {
        let (v, r) = @scan.read_json_str_or_num(b, ep, n)
        if v.length() > 0 {
          color_rgb = @model.parse_color_str(v)
        }
        r
      } else if idx == 3 {
        let (v, r) = @scan.read_json_str_or_num(b, ep, n)
        id = v
        r
      } else if idx == 4 {
        let (v, r) = @scan.read_json_str_or_num(b, ep, n)
        text = v
        r
      } else if idx == 7 {
        let (v, r) = @scan.read_json_str_or_num(b, ep, n)
        font_size = parse_px_font_size(v)
        r
      } else {
        @scan.skip_json_val(b, ep, n)
      }
      idx += 1
      nx
    })
    raw_rows.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb~,
        font_size~,
        text~,
      ),
    )
    @scan.skip_json_val(b, i0, n)
  })
  let total = raw_rows.length()
  let start = if danum > 0 && total > danum {
    total - danum
  } else if danum < 0 {
    0
  } else {
    0
  }
  for i in start..<total {
    let r = raw_rows[i]
    if r.text.trim().length() > 0 {
      out.push(r)
    }
  }
  out
}

///|
pub fn parse_5dm_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  // Collect optional parallel record IDs
  let rec_ids : Array[String] = []
  let rec_arr = @scan.locate_array_path(b, ["records"])
  if rec_arr >= 0 {
    @scan.for_each_array_elem(b, rec_arr, fn(pos) {
      let mut rid = ""
      let nx = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
        if @scan.key_eq(b, ks, ke, "id") {
          let (v, r) = @scan.read_json_str_or_num(b, vp, n)
          rid = v
          r
        } else {
          @scan.skip_json_val(b, vp, n)
        }
      })
      rec_ids.push(rid)
      nx
    })
  }
  let arr = @scan.locate_array_path(b, ["data"])
  if arr >= 0 {
    let mut row_i = 0
    @scan.for_each_array_elem(b, arr, fn(pos) {
      let i0 = @scan.skip_ws(b, pos, n)
      let mut id = if row_i < rec_ids.length() { rec_ids[row_i] } else { "" }
      let mut pos_ms = 0U
      let mut placement = @model.PLACEMENT_SCROLL_RTL
      let mut color_rgb = @model.COLOR_WHITE
      let mut opacity = -1
      let mut author = ""
      let mut text = ""
      let next = if i0 < n && b[i0] == b'[' {
        let mut idx = 0
        @scan.for_each_array_elem(b, i0 + 1, fn(ep) {
          let nx = if idx == 0 {
            let (v, r) = @scan.read_json_sec_ms(b, ep, n)
            pos_ms = v
            r
          } else if idx == 1 {
            let (v, r) = @scan.read_json_str_or_num(b, ep, n)
            placement = parse_5dm_placement_str(v)
            r
          } else if idx == 2 {
            let (v, r) = @scan.read_json_str_or_num(b, ep, n)
            let (c, op) = parse_color_with_alpha_flex(v)
            color_rgb = c
            opacity = op
            r
          } else if idx == 3 {
            let (v, r) = @scan.read_json_str_or_num(b, ep, n)
            if v != "0" {
              author = v
            }
            r
          } else if idx == 4 {
            let (v, r) = @scan.read_json_str_or_num(b, ep, n)
            text = v
            r
          } else {
            @scan.skip_json_val(b, ep, n)
          }
          idx += 1
          nx
        })
        @scan.skip_json_val(b, i0, n)
      } else {
        @scan.for_each_obj_field(b, i0, fn(ks, ke, vp) {
          if @scan.key_eq(b, ks, ke, "text") ||
            @scan.key_eq(b, ks, ke, "content") {
            let (v, r) = @scan.read_json_str_or_num(b, vp, n)
            text = v
            r
          } else if @scan.key_eq(b, ks, ke, "id") ||
            @scan.key_eq(b, ks, ke, "cid") {
            let (v, r) = @scan.read_json_str_or_num(b, vp, n)
            if v.length() > 0 {
              id = v
            }
            r
          } else if @scan.key_eq(b, ks, ke, "time") ||
            @scan.key_eq(b, ks, ke, "progress") {
            let (v, r) = @scan.read_json_sec_ms(b, vp, n)
            pos_ms = v
            r
          } else if @scan.key_eq(b, ks, ke, "type") ||
            @scan.key_eq(b, ks, ke, "position") {
            let (v, r) = @scan.read_json_str_or_num(b, vp, n)
            placement = parse_5dm_placement_str(v)
            r
          } else if @scan.key_eq(b, ks, ke, "color") {
            let (v, r) = @scan.read_json_str_or_num(b, vp, n)
            let (c, op) = parse_color_with_alpha_flex(v)
            color_rgb = c
            opacity = op
            r
          } else if @scan.key_eq(b, ks, ke, "user") ||
            @scan.key_eq(b, ks, ke, "author") {
            let (v, r) = @scan.read_json_str_or_num(b, vp, n)
            if v != "0" {
              author = v
            }
            r
          } else {
            @scan.skip_json_val(b, vp, n)
          }
        })
      }
      row_i += 1
      if text.trim().length() > 0 {
        out.push(
          @model.LiteRecord::new(
            id~,
            position_ms=pos_ms,
            placement~,
            color_rgb~,
            opacity~,
            author~,
            text~,
          ),
        )
      }
      next
    })
    return out
  }
  // records-only fallback
  if rec_arr >= 0 {
    @scan.for_each_array_elem(b, rec_arr, fn(pos) {
      let mut id = ""
      let mut pos_ms = 0U
      let mut text = ""
      let nx = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
        if @scan.key_eq(b, ks, ke, "id") {
          let (v, r) = @scan.read_json_str_or_num(b, vp, n)
          id = v
          r
        } else if @scan.key_eq(b, ks, ke, "time") {
          let (v, r) = @scan.read_json_sec_ms(b, vp, n)
          pos_ms = v
          r
        } else if @scan.key_eq(b, ks, ke, "text") {
          let (v, r) = @scan.read_json_str_or_num(b, vp, n)
          text = v
          r
        } else {
          @scan.skip_json_val(b, vp, n)
        }
      })
      if text.trim().length() > 0 {
        out.push(@model.LiteRecord::new(id~, position_ms=pos_ms, text~))
      }
      nx
    })
  }
  out
}

///|
fn parse_lanerc_bucket_bytes(
  b : Bytes,
  arr_pos : Int32,
  n : Int32,
  out : Array[@model.LiteRecord],
) -> Unit {
  if arr_pos < 0 || arr_pos >= n || b[arr_pos] != b'[' {
    return
  }
  @scan.for_each_array_elem(b, arr_pos + 1, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut opacity = -1
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 7 && @scan.key_eq(b, ks, ke, "content") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v.trim().to_owned()
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "id") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 6 && @scan.key_eq(b, ks, ke, "second") {
        let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
        pos_ms = v
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "position") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        placement = match v.to_int() {
          1 => @model.PLACEMENT_TOP
          2 => @model.PLACEMENT_BOTTOM
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        nx
      } else if klen == 6 && @scan.key_eq(b, ks, ke, "bcolor") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        let (c, op) = parse_color_with_alpha_flex(v)
        color_rgb = c
        opacity = op
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          opacity~,
          text~,
        ),
      )
    }
    next
  })
}

///|
pub fn parse_lanerc_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let root = unwrap_data_obj_pos(b, 0, n, 4)
  let old_p = @scan.find_obj_field(b, root, n, "old_barrages")
  if old_p >= 0 {
    parse_lanerc_bucket_bytes(b, @scan.skip_ws(b, old_p, n), n, out)
  }
  let new_p = @scan.find_obj_field(b, root, n, "new_barrages")
  if new_p >= 0 {
    parse_lanerc_bucket_bytes(b, @scan.skip_ws(b, new_p, n), n, out)
  }
  out
}

///|
pub fn parse_jiongciyuan_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  // Bullet envelope: { data: [ { time, list: [{my, content, color}] } ] }
  let data_pos = @scan.find_obj_field(b, 0, n, "data")
  if data_pos >= 0 && data_pos < n && b[data_pos] == b'[' {
    // Check if elements look like bullet groups (`list`) or legacy items (`time_point`)
    if @model.bytes_contains_ascii(b, "\"list\"") {
      @scan.for_each_array_elem(b, data_pos + 1, fn(pos) {
        let mut group_ms = 0U
        let mut list_pos = -1
        let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
          if @scan.key_eq(b, ks, ke, "time") {
            let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
            group_ms = v
            nx
          } else if @scan.key_eq(b, ks, ke, "list") {
            list_pos = @scan.skip_ws(b, vp, n)
            @scan.skip_json_val(b, vp, n)
          } else {
            @scan.skip_json_val(b, vp, n)
          }
        })
        if list_pos >= 0 && list_pos < n && b[list_pos] == b'[' {
          @scan.for_each_array_elem(b, list_pos + 1, fn(ep) {
            let mut text = ""
            let mut color_rgb = @model.COLOR_WHITE
            let mut opacity = -1
            let enx = @scan.for_each_obj_field(b, ep, fn(iks, ike, ivp) {
              if @scan.key_eq(b, iks, ike, "content") {
                let (v, r) = @scan.read_json_str_or_num(b, ivp, n)
                text = v
                r
              } else if @scan.key_eq(b, iks, ike, "color") {
                let (v, r) = @scan.read_json_str_or_num(b, ivp, n)
                let (c, op) = parse_color_with_alpha_flex(v)
                color_rgb = c
                opacity = op
                r
              } else {
                @scan.skip_json_val(b, ivp, n)
              }
            })
            if text.trim().length() > 0 {
              out.push(
                @model.LiteRecord::new(
                  position_ms=group_ms,
                  color_rgb~,
                  opacity~,
                  text~,
                ),
              )
            }
            enx
          })
        }
        next
      })
      return out
    }
  }
  // Legacy envelope: unwrap .data up to 4 layers -> items[] or bare array
  let root = unwrap_data_obj_pos(b, 0, n, 4)
  let mut arr = -1
  let items_p = @scan.find_obj_field(b, root, n, "items")
  if items_p >= 0 && items_p < n && b[items_p] == b'[' {
    arr = items_p + 1
  } else if data_pos >= 0 && data_pos < n && b[data_pos] == b'[' {
    arr = data_pos + 1
  } else {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut author = ""
    let mut pos_ms = 0U
    let mut content_raw = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 7 && @scan.key_eq(b, ks, ke, "content") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        content_raw = v
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "id") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "uid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if v != "0" {
          author = v
        }
        nx
      } else if klen == 10 && @scan.key_eq(b, ks, ke, "time_point") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v >= 0L {
          pos_ms = v.to_int().reinterpret_as_uint()
        }
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    let (text, color_rgb, placement, opacity) = parse_jiongciyuan_inner_full(
      content_raw,
    )
    if text.trim().length() > 0 {
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          opacity~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_dongmanguo_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let root = unwrap_data_obj_pos(b, 0, n, 4)
  let mut arr = -1
  let list_p = @scan.find_obj_field(b, root, n, "list")
  if list_p >= 0 && list_p < n && b[list_p] == b'[' {
    arr = list_p + 1
  } else {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut opacity = -1
    let mut font_size = @model.DEFAULT_FONT_SIZE
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 4 && @scan.key_eq(b, ks, ke, "text") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "id") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "time") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v >= 0L {
          pos_ms = v.to_int().reinterpret_as_uint()
        }
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "type") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        placement = match v.to_int() {
          1 => @model.PLACEMENT_TOP
          2 => @model.PLACEMENT_BOTTOM
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "color") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        let (c, op) = parse_color_with_alpha_flex(v)
        color_rgb = c
        opacity = op
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "fontSize") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        let fv = v.to_int()
        font_size = if fv == 18 || fv == 25 || fv == 36 {
          fv
        } else {
          @model.DEFAULT_FONT_SIZE
        }
        nx
      } else if klen == 6 && @scan.key_eq(b, ks, ke, "author") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if v != "0" {
          author = v
        }
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          opacity~,
          font_size~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_bili_json_up_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.locate_array_path(b, ["data", "result"])
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id_str = ""
    let mut id_num = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut font_size = @model.DEFAULT_FONT_SIZE
    let mut send_time = 0L
    let mut author = ""
    let mut text = ""
    let mut like_count = -1
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 3 && @scan.key_eq(b, ks, ke, "msg") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 6 && @scan.key_eq(b, ks, ke, "id_str") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id_str = v
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "id") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id_num = v
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "progress") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v >= 0L {
          pos_ms = v.to_int().reinterpret_as_uint()
        }
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "mode") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        placement = @model.bili_mode_to_lite_mode(v.to_int())
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "color") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        let h = @model.parse_hex_rgb_str(v)
        if h >= 0 {
          color_rgb = h.reinterpret_as_uint()
        }
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "fontsize") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v > 0L {
          font_size = v.to_int()
        }
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "ctime") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v > 0L {
          send_time = v
        }
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "mid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if v != "0" {
          author = v
        }
        nx
      } else if klen == 10 && @scan.key_eq(b, ks, ke, "like_count") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        like_count = v.to_int()
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    let id = if id_str.length() > 0 && id_str != "0" {
      id_str
    } else if id_num.length() > 0 && id_num != "0" {
      id_num
    } else {
      ""
    }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb~,
        like_count~,
        font_size~,
        send_time~,
        author~,
        text~,
      ),
    )
    next
  })
  out
}

///|
pub fn parse_danuni_v2_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.locate_array_path(b, [])
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut prog_str = ""
    let mut has_extra_str = false
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut font_size = @model.DEFAULT_FONT_SIZE
    let mut send_time = 0L
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 7 && @scan.key_eq(b, ks, ke, "content") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "DMID") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "progress") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        prog_str = v
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "extraStr") {
        has_extra_str = true
        @scan.skip_json_val(b, vp, n)
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "mode") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        placement = match v.to_int() {
          1 => @model.PLACEMENT_BOTTOM
          2 => @model.PLACEMENT_TOP
          3 => @model.PLACEMENT_SCROLL_LTR
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "fontsize") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v > 0L {
          font_size = v.to_int()
        }
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "color") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        color_rgb = v.to_int().reinterpret_as_uint() & 0xFFFFFFU
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "senderID") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        author = parse_danuni_id_part(v)
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "ctime") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if v.length() >= 19 && v.contains("T") {
          send_time = parse_iso8601_utc(v)
        } else if v.length() > 0 {
          let raw = @model.parse_i64_str(v)
          send_time = if raw > 100000000000L {
            raw / 1000L
          } else if raw > 0L {
            raw
          } else {
            0L
          }
        }
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if prog_str.length() > 0 {
      if has_extra_str || prog_str.contains(".") {
        pos_ms = @model.parse_sec_str_to_ms(prog_str)
      } else {
        let v = @model.parse_i64_str(prog_str)
        if v >= 0L {
          pos_ms = v.to_int().reinterpret_as_uint()
        }
      }
    }
    out.push(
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
    next
  })
  out
}
