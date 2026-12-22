// JS-target host-FFI Lite JSON parsers (Group B + unified dispatcher for all 24 JSON adapters).

///|
fn js_unwrap_data(root : @scan.JsVal, max_depth : Int32) -> @scan.JsVal {
  let mut cur = root
  for _ in 0..<max_depth {
    if !@scan.js_is_object(cur) {
      break
    }
    let next = @scan.js_get(cur, "data")
    if !@scan.js_is_object(next) {
      break
    }
    cur = next
  }
  cur
}

///|
pub fn parse_xigua_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.js_get(root, "data")
  if !@scan.js_is_array(arr) && @scan.js_is_array(root) {
    arr = root
  }
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "text")
    if text.trim().length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "danmaku_id")
    let raw_pos = js_i64_prop(it, "offset_time")
    let pos_ms = if raw_pos >= 0L {
      raw_pos.to_int().reinterpret_as_uint()
    } else {
      0U
    }
    let tc = @model.parse_hex_rgb_str(@scan.js_str_prop(it, "text_color"))
    let mut g0 = -1
    let mut g_last = -1
    let gc = @scan.js_get(it, "gradient_colors")
    if @scan.js_is_array(gc) {
      let gn = @scan.js_arr_len(gc)
      for j in 0..<gn {
        let h = @model.parse_hex_rgb_str(@scan.js_str(@scan.js_arr_get(gc, j)))
        if h >= 0 {
          if g0 < 0 {
            g0 = h
          } else {
            g_last = h
          }
        }
      }
    }
    let color_rgb = if tc >= 0 {
      tc.reinterpret_as_uint()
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
    let like_count = if @scan.js_has_prop(it, "digg_count") {
      @scan.js_int_prop(it, "digg_count", -1)
    } else {
      -1
    }
    let uinfo = @scan.js_get(it, "user_info")
    let author = if @scan.js_is_object(uinfo) {
      @scan.js_str_prop(uinfo, "user_id")
    } else {
      ""
    }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        color_rgb~,
        grad_end_rgb~,
        like_count~,
        author~,
        text~,
      ),
    )
  }
  out
}

///|
pub fn parse_baha_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.js_get(@scan.js_get(root, "data"), "danmu")
  if !@scan.js_is_array(arr) {
    arr = @scan.js_get(root, "danmu")
  }
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "text")
    if text.length() == 0 {
      continue
    }
    let sn = js_i64_prop(it, "sn")
    let id = if sn > 0L { sn.to_string() } else { "" }
    let pos_ms = baha_position_ms(js_i64_prop(it, "time"))
    let placement = match @scan.js_int_prop(it, "position", 0) {
      1 => @model.PLACEMENT_TOP
      2 => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let h = @model.parse_hex_rgb_str(@scan.js_str_prop(it, "color"))
    let color_rgb = if h >= 0 {
      h.reinterpret_as_uint()
    } else {
      @model.COLOR_WHITE
    }
    let font_size = parse_baha_size(@scan.js_int_prop(it, "size", 1))
    let author = @scan.js_str_prop(it, "userid")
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
  out
}

///|
pub fn parse_dplayer_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.js_get(root, "data")
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let row = @scan.js_arr_get(arr, i)
    if !@scan.js_is_array(row) || @scan.js_arr_len(row) < 5 {
      continue
    }
    let text = @scan.js_str(@scan.js_arr_get(row, 4))
    if text.length() == 0 {
      continue
    }
    let pos_ms = js_sec_to_ms(@scan.js_arr_get(row, 0))
    let placement = match @scan.js_int(@scan.js_arr_get(row, 1), 0) {
      1 => @model.PLACEMENT_TOP
      2 => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let c = @scan.js_int(@scan.js_arr_get(row, 2), 0)
    let color_rgb = if c > 0 {
      (c & 0xFFFFFF).reinterpret_as_uint()
    } else {
      @model.COLOR_WHITE
    }
    let author = @scan.js_str(@scan.js_arr_get(row, 3))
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
  out
}

///|
pub fn parse_artplayer_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = if @scan.js_is_array(root) {
    root
  } else {
    @scan.js_get(root, "danmuku")
  }
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "text")
    let mode_raw = @scan.js_int_prop(it, "mode", 0)
    if text.trim().length() == 0 || mode_raw < 0 || mode_raw > 2 {
      continue
    }
    let id = @scan.js_str_prop(it, "id")
    let pos_ms = js_sec_prop_to_ms(it, "time")
    let placement = match mode_raw {
      1 => @model.PLACEMENT_TOP
      2 => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let h = @model.parse_hex_rgb_str(@scan.js_str_prop(it, "color"))
    let color_rgb = if h >= 0 {
      h.reinterpret_as_uint()
    } else {
      @model.COLOR_WHITE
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
  out
}

///|
pub fn parse_animeko_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = if @scan.js_is_array(root) {
    root
  } else {
    @scan.js_get(root, "danmakuList")
  }
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let info = @scan.js_get(it, "danmakuInfo")
    if !@scan.js_is_object(info) {
      continue
    }
    let text = @scan.js_str_prop(info, "text")
    let loc = @scan.js_str_prop(info, "location")
    if text.trim().length() == 0 ||
      (loc != "TOP" && loc != "BOTTOM" && loc != "NORMAL") {
      continue
    }
    let id = @scan.js_str_prop(it, "id")
    let author = @scan.js_str_prop(it, "senderId")
    let raw_pos = js_i64_prop(info, "playTime")
    let pos_ms = if raw_pos >= 0L {
      raw_pos.to_int().reinterpret_as_uint()
    } else {
      0U
    }
    let c = @scan.js_int_prop(info, "color", -1)
    let color_rgb = if c >= 0 && c <= 0xFFFFFF {
      c.reinterpret_as_uint()
    } else {
      @model.COLOR_WHITE
    }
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
  out
}

///|
pub fn parse_vod_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let danum = if @scan.js_has_prop(root, "danum") {
    @scan.js_int_prop(root, "danum", -1)
  } else {
    -1
  }
  if danum == 0 {
    return out
  }
  let arr = @scan.js_get(root, "danmuku")
  if !@scan.js_is_array(arr) {
    return out
  }
  let total = @scan.js_arr_len(arr)
  let start = if danum > 0 && total > danum { total - danum } else { 0 }
  for i in start..<total {
    let row = @scan.js_arr_get(arr, i)
    if !@scan.js_is_array(row) || @scan.js_arr_len(row) < 5 {
      continue
    }
    let text = @scan.js_str(@scan.js_arr_get(row, 4))
    if text.trim().length() == 0 {
      continue
    }
    let pos_ms = js_sec_to_ms(@scan.js_arr_get(row, 0))
    let placement = match
      @scan.js_str(@scan.js_arr_get(row, 1)).trim().to_lower() {
      "top" => @model.PLACEMENT_TOP
      "bottom" => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let cstr = @scan.js_str(@scan.js_arr_get(row, 2))
    let color_rgb = if cstr.length() > 0 {
      @model.parse_color_str(cstr)
    } else {
      @model.COLOR_WHITE
    }
    let id = @scan.js_str(@scan.js_arr_get(row, 3))
    let font_size = if @scan.js_arr_len(row) > 7 {
      parse_px_font_size(@scan.js_str(@scan.js_arr_get(row, 7)))
    } else {
      @model.DEFAULT_FONT_SIZE
    }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb~,
        font_size~,
        text~,
      ),
    )
  }
  out
}

///|
pub fn parse_5dm_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let recs = @scan.js_get(root, "records")
  let has_recs = @scan.js_is_array(recs)
  let rec_len = if has_recs { @scan.js_arr_len(recs) } else { 0 }
  let arr = @scan.js_get(root, "data")
  if @scan.js_is_array(arr) {
    let n = @scan.js_arr_len(arr)
    for i in 0..<n {
      let item = @scan.js_arr_get(arr, i)
      let mut id = if i < rec_len {
        @scan.js_str_prop(@scan.js_arr_get(recs, i), "id")
      } else {
        ""
      }
      let mut pos_ms = 0U
      let mut placement = @model.PLACEMENT_SCROLL_RTL
      let mut color_rgb = @model.COLOR_WHITE
      let mut opacity = -1
      let mut author = ""
      let mut text = ""
      if @scan.js_is_array(item) && @scan.js_arr_len(item) >= 5 {
        pos_ms = js_sec_to_ms(@scan.js_arr_get(item, 0))
        placement = parse_5dm_placement_str(
          @scan.js_str(@scan.js_arr_get(item, 1)),
        )
        let (c, op) = parse_color_with_alpha_flex(
          @scan.js_str(@scan.js_arr_get(item, 2)),
        )
        color_rgb = c
        opacity = op
        let a = @scan.js_str(@scan.js_arr_get(item, 3))
        if a != "0" {
          author = a
        }
        text = @scan.js_str(@scan.js_arr_get(item, 4))
      } else if @scan.js_is_object(item) {
        let t1 = @scan.js_str_prop(item, "text")
        text = if t1.length() > 0 {
          t1
        } else {
          @scan.js_str_prop(item, "content")
        }
        let id1 = @scan.js_str_prop(item, "id")
        if id1.length() > 0 {
          id = id1
        } else {
          let cid = @scan.js_str_prop(item, "cid")
          if cid.length() > 0 {
            id = cid
          }
        }
        pos_ms = if @scan.js_has_prop(item, "time") {
          js_sec_prop_to_ms(item, "time")
        } else {
          js_sec_prop_to_ms(item, "progress")
        }
        let pl_s = if @scan.js_has_prop(item, "type") {
          @scan.js_str_prop(item, "type")
        } else {
          @scan.js_str_prop(item, "position")
        }
        placement = parse_5dm_placement_str(pl_s)
        let (c, op) = parse_color_with_alpha_flex(
          @scan.js_str_prop(item, "color"),
        )
        color_rgb = c
        opacity = op
        let a1 = @scan.js_str_prop(item, "user")
        let a = if a1.length() > 0 {
          a1
        } else {
          @scan.js_str_prop(item, "author")
        }
        if a != "0" {
          author = a
        }
      }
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
    }
    return out
  }
  if has_recs {
    for i in 0..<rec_len {
      let r = @scan.js_arr_get(recs, i)
      let text = @scan.js_str_prop(r, "text")
      if text.trim().length() > 0 {
        let id = @scan.js_str_prop(r, "id")
        let pos_ms = js_sec_prop_to_ms(r, "time")
        out.push(@model.LiteRecord::new(id~, position_ms=pos_ms, text~))
      }
    }
  }
  out
}

///|
fn push_lanerc_js_bucket(
  arr : @scan.JsVal,
  out : Array[@model.LiteRecord],
) -> Unit {
  if !@scan.js_is_array(arr) {
    return
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "content").trim().to_owned()
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "id")
    let pos_ms = js_sec_prop_to_ms(it, "second")
    let placement = match @scan.js_int_prop(it, "position", 0) {
      1 => @model.PLACEMENT_TOP
      2 => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let (color_rgb, opacity) = parse_color_with_alpha_flex(
      @scan.js_str_prop(it, "bcolor"),
    )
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
}

///|
pub fn parse_lanerc_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let unwrapped = js_unwrap_data(root, 4)
  push_lanerc_js_bucket(@scan.js_get(unwrapped, "old_barrages"), out)
  push_lanerc_js_bucket(@scan.js_get(unwrapped, "new_barrages"), out)
  out
}

///|
pub fn parse_jiongciyuan_json_js(
  root : @scan.JsVal,
) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let data = @scan.js_get(root, "data")
  if @scan.js_is_array(data) && @scan.js_arr_len(data) > 0 {
    let first = @scan.js_arr_get(data, 0)
    if @scan.js_is_object(first) &&
      @scan.js_is_array(@scan.js_get(first, "list")) {
      let n = @scan.js_arr_len(data)
      for i in 0..<n {
        let g = @scan.js_arr_get(data, i)
        let group_ms = js_sec_prop_to_ms(g, "time")
        let list = @scan.js_get(g, "list")
        if @scan.js_is_array(list) {
          let m = @scan.js_arr_len(list)
          for j in 0..<m {
            let it = @scan.js_arr_get(list, j)
            let text = @scan.js_str_prop(it, "content")
            if text.trim().length() == 0 {
              continue
            }
            let (color_rgb, opacity) = parse_color_with_alpha_flex(
              @scan.js_str_prop(it, "color"),
            )
            out.push(
              @model.LiteRecord::new(
                position_ms=group_ms,
                color_rgb~,
                opacity~,
                text~,
              ),
            )
          }
        }
      }
      return out
    }
  }
  let unwrapped = js_unwrap_data(root, 4)
  let mut arr = @scan.js_get(unwrapped, "items")
  if !@scan.js_is_array(arr) && @scan.js_is_array(data) {
    arr = data
  }
  if !@scan.js_is_array(arr) && @scan.js_is_array(root) {
    arr = root
  }
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let id = @scan.js_str_prop(it, "id")
    let uid = @scan.js_str_prop(it, "uid")
    let author = if uid != "0" { uid } else { "" }
    let raw_pos = js_i64_prop(it, "time_point")
    let pos_ms = if raw_pos >= 0L {
      raw_pos.to_int().reinterpret_as_uint()
    } else {
      0U
    }
    let content_raw = @scan.js_str_prop(it, "content")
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
  }
  out
}

///|
pub fn parse_dongmanguo_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let unwrapped = js_unwrap_data(root, 4)
  let mut arr = @scan.js_get(unwrapped, "list")
  if !@scan.js_is_array(arr) && @scan.js_is_array(root) {
    arr = root
  }
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "text")
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "id")
    let raw_pos = js_i64_prop(it, "time")
    let pos_ms = if raw_pos >= 0L {
      raw_pos.to_int().reinterpret_as_uint()
    } else {
      0U
    }
    let placement = match @scan.js_int_prop(it, "type", 0) {
      1 => @model.PLACEMENT_TOP
      2 => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let (color_rgb, opacity) = parse_color_with_alpha_flex(
      @scan.js_str_prop(it, "color"),
    )
    let fv = @scan.js_int_prop(it, "fontSize", 0)
    let font_size = if fv == 18 || fv == 25 || fv == 36 {
      fv
    } else {
      @model.DEFAULT_FONT_SIZE
    }
    let a = @scan.js_str_prop(it, "author")
    let author = if a != "0" { a } else { "" }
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
  out
}

///|
pub fn parse_bili_json_up_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.js_get(@scan.js_get(root, "data"), "result")
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "msg")
    let id_str = @scan.js_str_prop(it, "id_str")
    let id_num = @scan.js_str_prop(it, "id")
    let id = if id_str.length() > 0 && id_str != "0" {
      id_str
    } else if id_num.length() > 0 && id_num != "0" {
      id_num
    } else {
      ""
    }
    let raw_pos = js_i64_prop(it, "progress")
    let pos_ms = if raw_pos >= 0L {
      raw_pos.to_int().reinterpret_as_uint()
    } else {
      0U
    }
    let placement = @model.bili_mode_to_lite_mode(
      @scan.js_int_prop(it, "mode", 1),
    )
    let h = @model.parse_hex_rgb_str(@scan.js_str_prop(it, "color"))
    let color_rgb = if h >= 0 {
      h.reinterpret_as_uint()
    } else {
      @model.COLOR_WHITE
    }
    let fs = @scan.js_int_prop(it, "fontsize", 0)
    let font_size = if fs > 0 { fs } else { @model.DEFAULT_FONT_SIZE }
    let ctime = js_i64_prop(it, "ctime")
    let send_time = if ctime > 0L { ctime } else { 0L }
    let mid = @scan.js_str_prop(it, "mid")
    let author = if mid != "0" { mid } else { "" }
    let like_count = if @scan.js_has_prop(it, "like_count") {
      @scan.js_int_prop(it, "like_count", -1)
    } else {
      -1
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
  }
  out
}

///|
pub fn parse_danuni_v2_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  if !@scan.js_is_array(root) {
    return out
  }
  let n = @scan.js_arr_len(root)
  for i in 0..<n {
    let it = @scan.js_arr_get(root, i)
    let text = @scan.js_str_prop(it, "content")
    let id = @scan.js_str_prop(it, "DMID")
    let prog_s = @scan.js_str_prop(it, "progress")
    let has_extra_str = @scan.js_has_prop(it, "extraStr")
    let pos_ms = if prog_s.length() > 0 {
      if has_extra_str || prog_s.contains(".") {
        @model.parse_sec_str_to_ms(prog_s)
      } else {
        let v = @model.parse_i64_str(prog_s)
        if v >= 0L {
          v.to_int().reinterpret_as_uint()
        } else {
          0U
        }
      }
    } else {
      0U
    }
    let placement = match @scan.js_int_prop(it, "mode", 0) {
      1 => @model.PLACEMENT_BOTTOM
      2 => @model.PLACEMENT_TOP
      3 => @model.PLACEMENT_SCROLL_LTR
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let fs = @scan.js_int_prop(it, "fontsize", 0)
    let font_size = if fs > 0 { fs } else { @model.DEFAULT_FONT_SIZE }
    let color_rgb = if @scan.js_has_prop(it, "color") {
      (@scan.js_int_prop(it, "color", 0xFFFFFF) & 0xFFFFFF).reinterpret_as_uint()
    } else {
      @model.COLOR_WHITE
    }
    let author = parse_danuni_id_part(@scan.js_str_prop(it, "senderID"))
    let cs = @scan.js_str_prop(it, "ctime")
    let send_time = if cs.length() >= 19 && cs.contains("T") {
      parse_iso8601_utc(cs)
    } else if cs.length() > 0 {
      let raw = @model.parse_i64_str(cs)
      if raw > 100000000000L {
        raw / 1000L
      } else if raw > 0L {
        raw
      } else {
        0L
      }
    } else {
      0L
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
  }
  out
}

///|
pub fn parse_json_object_js(
  adapter_id : String,
  root : @scan.JsVal,
) -> Array[@model.LiteRecord]? {
  match adapter_id {
    "dan_any.adapter.tencent-json" | "tencent-json" =>
      Some(parse_tencent_json_js(root))
    "dan_any.adapter.youku-json" | "youku-json" =>
      Some(parse_youku_json_js(root))
    "dan_any.adapter.mgtv-json" | "mgtv-json" => Some(parse_mgtv_json_js(root))
    "dan_any.adapter.ddplay-json" | "ddplay-json" =>
      Some(parse_ddplay_json_js(root))
    "dan_any.adapter.hanjutv-json" | "hanjutv-json" =>
      Some(parse_hanjutv_json_js(root))
    "dan_any.adapter.hongguo-json" | "hongguo-json" =>
      Some(parse_hongguo_json_js(root))
    "dan_any.adapter.migu-json" | "migu-json" => Some(parse_migu_json_js(root))
    "dan_any.adapter.sohu-json" | "sohu-json" => Some(parse_sohu_json_js(root))
    "dan_any.adapter.renren-json" | "renren-json" =>
      Some(parse_renren_json_js(root))
    "dan_any.adapter.leshi-json" | "leshi-json" =>
      Some(parse_leshi_json_js(root))
    "dan_any.adapter.maiduidui-json" | "maiduidui-json" =>
      Some(parse_maiduidui_json_js(root))
    "dan_any.adapter.aiyifan-json" | "aiyifan-json" =>
      Some(parse_aiyifan_json_js(root))
    "dan_any.adapter.xigua-json" | "xigua-json" =>
      Some(parse_xigua_json_js(root))
    "dan_any.adapter.baha-json" | "baha-json" => Some(parse_baha_json_js(root))
    "dan_any.adapter.dplayer-json" | "dplayer-json" =>
      Some(parse_dplayer_json_js(root))
    "dan_any.adapter.artplayer-json" | "artplayer-json" =>
      Some(parse_artplayer_json_js(root))
    "dan_any.adapter.animeko-json" | "animeko-json" =>
      Some(parse_animeko_json_js(root))
    "dan_any.adapter.vod-json" | "vod-json" => Some(parse_vod_json_js(root))
    "dan_any.adapter.5dm-json" | "5dm-json" => Some(parse_5dm_json_js(root))
    "dan_any.adapter.lanerc-json" | "lanerc-json" =>
      Some(parse_lanerc_json_js(root))
    "dan_any.adapter.jiongciyuan-json" | "jiongciyuan-json" =>
      Some(parse_jiongciyuan_json_js(root))
    "dan_any.adapter.dongmanguo-json" | "dongmanguo-json" =>
      Some(parse_dongmanguo_json_js(root))
    "dan_any.adapter.bili-json-up" | "bili-json-up" =>
      Some(parse_bili_json_up_js(root))
    "dan_any.adapter.danuni-v2-json" | "danuni-v2-json" =>
      Some(parse_danuni_v2_json_js(root))
    _ => None
  }
}

///|
pub fn parse_json_bytes_via_js_host(
  adapter_id : String,
  bytes : Bytes,
) -> Array[@model.LiteRecord]? {
  let clean = match adapter_id {
    "dan_any.adapter.leshi-json" | "leshi-json" => strip_jsonp_wrapper(bytes)
    _ => bytes
  }
  let parsed = @scan.js_parse_json_utf8(clean)
  if @scan.js_is_nullish(parsed) {
    return Some([])
  }
  parse_json_object_js(adapter_id, parsed)
}

///|
pub fn parse_json_bytes_native(
  _cid : String,
  _bytes : Bytes,
) -> Array[@model.LiteRecord]? {
  None
}
