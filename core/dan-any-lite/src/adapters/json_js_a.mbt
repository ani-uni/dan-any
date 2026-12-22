// JS-target host-FFI Lite JSON parsers (Group A: 12 major streaming platforms).
// Directly reads V8 JS objects without re-serialization or MoonBit @json DOM trees.

///|
fn js_sec_to_ms(v : @scan.JsVal) -> UInt32 {
  let d = @scan.js_f64(v, -1.0)
  if d < 0.0 || d >= 4294968.0 {
    return 0U
  }
  let scaled = d * 1000.0
  let ms = scaled.round()
  // UInt32 毫秒范围内，二进制浮点可能把十进制半值推到舍入线另一侧。
  if (scaled - ms).abs() >= 0.499999 {
    let raw = @scan.js_str(v)
    if !raw.contains("e") && !raw.contains("E") {
      return @model.parse_sec_str_to_ms(raw)
    }
  }
  if ms > 4294967295.0 {
    0U
  } else {
    ms.to_int64().to_uint()
  }
}

///|
fn js_sec_prop_to_ms(obj : @scan.JsVal, key : String) -> UInt32 {
  js_sec_to_ms(@scan.js_get(obj, key))
}

///|
fn js_i64_prop(obj : @scan.JsVal, key : String) -> Int64 {
  let s = @scan.js_i64_str_prop(obj, key)
  if s.length() == 0 {
    0L
  } else {
    @model.parse_i64_str(s)
  }
}

///|
pub fn parse_tencent_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.js_get(root, "barrage_list")
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "content")
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "id")
    let raw_pos = js_i64_prop(it, "time_offset")
    let pos_ms = if raw_pos >= 0L {
      raw_pos.to_int().reinterpret_as_uint()
    } else {
      0U
    }
    let track = @scan.js_int_prop(it, "track_type", 0)
    let placement = if track == 1 {
      @model.PLACEMENT_TOP
    } else {
      @model.PLACEMENT_SCROLL_RTL
    }
    let cs = @scan.js_str_prop(it, "content_style")
    let (color_rgb, grad_end_rgb) = if cs.length() > 0 {
      parse_tencent_content_style(cs)
    } else {
      (@model.COLOR_WHITE, -1)
    }
    let like_count = if @scan.js_has_prop(it, "up_count") {
      @scan.js_int_prop(it, "up_count", -1)
    } else {
      -1
    }
    let ctime = js_i64_prop(it, "create_time")
    let send_time = if ctime > 0L { ctime } else { 0L }
    let vuid = @scan.js_str_prop(it, "vuid")
    let author = if vuid.length() > 0 && vuid != "0" {
      vuid
    } else {
      let uin = @scan.js_str_prop(it, "uin")
      if uin != "0" {
        uin
      } else {
        ""
      }
    }
    out.push(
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
  out
}

///|
pub fn parse_youku_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut target = root
  let data = @scan.js_get(root, "data")
  if @scan.js_is_object(data) {
    let res = @scan.js_get(data, "result")
    if !@scan.js_is_nullish(res) &&
      !@scan.js_is_array(res) &&
      !@scan.js_is_object(res) {
      let parsed = @scan.js_parse_json_str(@scan.js_str(res))
      if !@scan.js_is_nullish(parsed) {
        target = parsed
      }
    }
  }
  let mut arr = @scan.js_get(@scan.js_get(target, "data"), "result")
  if !@scan.js_is_array(arr) {
    arr = @scan.js_get(@scan.js_get(target, "data"), "list")
  }
  if !@scan.js_is_array(arr) {
    arr = @scan.js_get(target, "result")
  }
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "content")
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "id")
    let raw_pos = js_i64_prop(it, "playat")
    let pos_ms = if raw_pos >= 0L {
      raw_pos.to_int().reinterpret_as_uint()
    } else {
      0U
    }
    let author = @scan.js_str_prop(it, "uid")
    let send_time = parse_beijing_datetime(@scan.js_str_prop(it, "createtime"))
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let prop_val = @scan.js_get(it, "propertis")
    if @scan.js_is_object(prop_val) {
      let pv = @scan.js_int_prop(prop_val, "pos", 0)
      placement = match pv {
        4 => @model.PLACEMENT_TOP
        6 => @model.PLACEMENT_BOTTOM
        _ => @model.PLACEMENT_SCROLL_RTL
      }
      let cstr = @scan.js_str_prop(prop_val, "color")
      if cstr.length() > 0 {
        color_rgb = @model.parse_color_str(cstr)
      } else {
        let gc = @scan.js_get(prop_val, "gradientColors")
        if @scan.js_is_array(gc) && @scan.js_arr_len(gc) > 0 {
          let h = @model.parse_hex_rgb_str(
            @scan.js_str(@scan.js_arr_get(gc, 0)),
          )
          if h >= 0 {
            color_rgb = h.reinterpret_as_uint()
          }
        }
      }
    } else if !@scan.js_is_nullish(prop_val) {
      let (pl, c) = parse_youku_propertis_str(@scan.js_str(prop_val))
      placement = pl
      color_rgb = c
    }
    let mut like_count = -1
    let ext_val = @scan.js_get(it, "extFields")
    if @scan.js_is_object(ext_val) {
      if @scan.js_has_prop(ext_val, "voteUp") {
        like_count = @scan.js_int_prop(ext_val, "voteUp", -1)
      }
    } else if !@scan.js_is_nullish(ext_val) {
      like_count = parse_youku_ext_fields_str(@scan.js_str(ext_val))
    }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb~,
        like_count~,
        send_time~,
        author~,
        text~,
      ),
    )
  }
  out
}

///|
fn js_mgtv_rgb_obj(v : @scan.JsVal) -> Int32 {
  if !@scan.js_is_object(v) {
    return -1
  }
  let r = @scan.js_int_prop(v, "r", -1)
  let g = @scan.js_int_prop(v, "g", -1)
  let b = @scan.js_int_prop(v, "b", -1)
  if r >= 0 && g >= 0 && b >= 0 && r <= 255 && g <= 255 && b <= 255 {
    (r << 16) | (g << 8) | b
  } else {
    -1
  }
}

///|
pub fn parse_mgtv_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.js_get(@scan.js_get(root, "data"), "items")
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "content")
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "ids")
    let raw_pos = js_i64_prop(it, "time")
    let pos_ms = if raw_pos >= 0L {
      raw_pos.to_int().reinterpret_as_uint()
    } else {
      0U
    }
    let placement = match @scan.js_int_prop(it, "v2_position", 0) {
      1 => @model.PLACEMENT_TOP
      2 => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let mut color_rgb = @model.COLOR_WHITE
    let mut grad_end_rgb = -1
    let v2c = @scan.js_get(it, "v2_color")
    if @scan.js_is_object(v2c) {
      let left = js_mgtv_rgb_obj(@scan.js_get(v2c, "color_left"))
      let right = js_mgtv_rgb_obj(@scan.js_get(v2c, "color_right"))
      if left >= 0 {
        color_rgb = left.reinterpret_as_uint()
        if right >= 0 && right != left {
          grad_end_rgb = right
        }
      }
    }
    let like_count = if @scan.js_has_prop(it, "v2_up_count") {
      @scan.js_int_prop(it, "v2_up_count", -1)
    } else if @scan.js_has_prop(it, "up") {
      @scan.js_int_prop(it, "up", -1)
    } else {
      -1
    }
    let uid = @scan.js_str_prop(it, "uid")
    let author = if uid != "0" { uid } else { "" }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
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
pub fn parse_ddplay_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.js_get(root, "comments")
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "m")
    let p_str = @scan.js_str_prop(it, "p")
    if text.length() == 0 || p_str.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "cid")
    let (pos_ms, placement, color_rgb, author) = parse_ddplay_p(p_str)
    let (_, grad_end_rgb) = parse_ddplay_color_v2(
      @scan.js_str_prop(it, "color_v2"),
    )
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb~,
        grad_end_rgb~,
        author~,
        text~,
      ),
    )
  }
  out
}

///|
pub fn parse_hanjutv_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.js_get(root, "danmus")
  if !@scan.js_is_array(arr) {
    arr = @scan.js_get(@scan.js_get(root, "data"), "danmus")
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
    let text = @scan.js_str_prop(it, "con")
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "did")
    let raw_pos = js_i64_prop(it, "t")
    let pos_ms = if raw_pos >= 0L {
      raw_pos.to_int().reinterpret_as_uint()
    } else {
      0U
    }
    let placement = if @scan.js_int_prop(it, "tp", 1) == 2 {
      @model.PLACEMENT_TOP
    } else {
      @model.PLACEMENT_SCROLL_RTL
    }
    let sc = if @scan.js_has_prop(it, "sc") {
      @scan.js_int_prop(it, "sc", 0xFFFFFF) & 0xFFFFFF
    } else {
      0xFFFFFF
    }
    let ec = if @scan.js_has_prop(it, "ec") {
      @scan.js_int_prop(it, "ec", -1) & 0xFFFFFF
    } else {
      -1
    }
    let grad_end_rgb = if ec >= 0 && ec != sc { ec } else { -1 }
    let like_count = if @scan.js_has_prop(it, "lc") {
      @scan.js_int_prop(it, "lc", -1)
    } else {
      -1
    }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb=sc.reinterpret_as_uint(),
        grad_end_rgb~,
        like_count~,
        text~,
      ),
    )
  }
  out
}

///|
pub fn parse_hongguo_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let data = @scan.js_get(root, "data")
  let web_arr = @scan.js_get(data, "items")
  if @scan.js_is_array(web_arr) {
    let n = @scan.js_arr_len(web_arr)
    for i in 0..<n {
      let it = @scan.js_arr_get(web_arr, i)
      let text = @scan.js_str_prop(it, "content")
      if text.length() == 0 {
        continue
      }
      let id = @scan.js_str_prop(it, "id")
      let pos_ms = if @scan.js_has_prop(it, "offset_time_ms") {
        let v = js_i64_prop(it, "offset_time_ms")
        if v >= 0L {
          v.to_int().reinterpret_as_uint()
        } else {
          0U
        }
      } else {
        js_sec_prop_to_ms(it, "offset_time")
      }
      let like_count = if @scan.js_has_prop(it, "digg_count") {
        @scan.js_int_prop(it, "digg_count", -1)
      } else {
        let st = @scan.js_get(it, "stat")
        if @scan.js_is_object(st) && @scan.js_has_prop(st, "digg_count") {
          @scan.js_int_prop(st, "digg_count", -1)
        } else {
          -1
        }
      }
      out.push(
        @model.LiteRecord::new(id~, position_ms=pos_ms, like_count~, text~),
      )
    }
    return out
  }
  let app_arr = @scan.js_get(data, "data_list")
  if !@scan.js_is_array(app_arr) {
    return out
  }
  let n = @scan.js_arr_len(app_arr)
  for i in 0..<n {
    let entry = @scan.js_arr_get(app_arr, i)
    let c = @scan.js_get(entry, "comment")
    if !@scan.js_is_object(c) {
      continue
    }
    let common = @scan.js_get(c, "common")
    let mut text = ""
    if @scan.js_is_object(common) {
      let cv = @scan.js_get(common, "content")
      if @scan.js_is_object(cv) {
        text = @scan.js_str_prop(cv, "text")
      } else if !@scan.js_is_nullish(cv) {
        text = @scan.js_str(cv)
      }
      if text.length() == 0 {
        text = @scan.js_str_prop(common, "text")
      }
    }
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(c, "comment_id")
    let ctime = js_i64_prop(c, "create_timestamp")
    let send_time = if ctime > 0L { ctime } else { 0L }
    let expand = @scan.js_get(c, "expand")
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    if @scan.js_is_object(expand) {
      let ot = js_i64_prop(expand, "offset_time")
      if ot >= 0L {
        pos_ms = ot.to_int().reinterpret_as_uint()
      }
      placement = match @scan.js_int_prop(expand, "danmaku_position_type", 0) {
        1 => @model.PLACEMENT_BOTTOM
        2 => @model.PLACEMENT_TOP
        _ => @model.PLACEMENT_SCROLL_RTL
      }
    }
    let st = @scan.js_get(c, "stat")
    let like_count = if @scan.js_is_object(st) &&
      @scan.js_has_prop(st, "digg_count") {
      @scan.js_int_prop(st, "digg_count", -1)
    } else {
      -1
    }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        like_count~,
        send_time~,
        text~,
      ),
    )
  }
  out
}

///|
pub fn parse_migu_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.js_get(@scan.js_get(root, "body"), "result")
  if !@scan.js_is_array(arr) {
    arr = @scan.js_get(root, "result")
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
    let mut text = @scan.js_str_prop(it, "msg")
    if text.length() == 0 {
      text = @scan.js_str_prop(it, "content")
    }
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "commentId")
    let pos_ms = js_sec_prop_to_ms(it, "playtime")
    let placement = match @scan.js_str_prop(it, "type") {
      "4" => @model.PLACEMENT_BOTTOM
      "5" => @model.PLACEMENT_TOP
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let (cl0, cl1) = parse_migu_color_list(@scan.js_str_prop(it, "colorList"))
    let tc = @scan.js_str_prop(it, "textcolor")
    let color_rgb = if cl0 >= 0 {
      cl0.reinterpret_as_uint()
    } else if tc.length() > 0 {
      @model.parse_color_str(tc)
    } else {
      @model.COLOR_WHITE
    }
    let like_count = if @scan.js_has_prop(it, "praiseCount") {
      @scan.js_int_prop(it, "praiseCount", -1)
    } else {
      -1
    }
    let raw_tsl = js_i64_prop(it, "tsl")
    let send_time = if raw_tsl > 100000000000L {
      raw_tsl / 1000L
    } else {
      raw_tsl
    }
    let author = @scan.js_str_prop(it, "uid")
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb~,
        grad_end_rgb=cl1,
        like_count~,
        send_time~,
        author~,
        text~,
      ),
    )
  }
  out
}

///|
pub fn parse_sohu_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let info = @scan.js_get(root, "info")
  let container = if @scan.js_is_object(info) { info } else { root }
  let mut default_color = @model.COLOR_WHITE
  let dfopt = @scan.js_get(container, "dfopt")
  if @scan.js_is_object(dfopt) {
    let cs = @scan.js_str_prop(dfopt, "c")
    if cs.length() > 0 {
      default_color = @model.parse_color_str(cs)
    }
  }
  let arr = @scan.js_get(container, "comments")
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "c")
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "i")
    let pos_ms = js_sec_prop_to_ms(it, "v")
    let mut color_rgb = default_color
    let t_obj = @scan.js_get(it, "t")
    if @scan.js_is_object(t_obj) {
      let cs = @scan.js_str_prop(t_obj, "c")
      if cs.length() > 0 {
        color_rgb = @model.parse_color_str(cs)
      }
    }
    let like_count = if @scan.js_has_prop(it, "fcount") {
      @scan.js_int_prop(it, "fcount", -1)
    } else {
      -1
    }
    let ctime = js_i64_prop(it, "created")
    let send_time = if ctime > 0L { ctime } else { 0L }
    let author = @scan.js_str_prop(it, "uid")
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        color_rgb~,
        like_count~,
        send_time~,
        author~,
        text~,
      ),
    )
  }
  out
}

///|
pub fn parse_renren_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.js_get(@scan.js_get(root, "data"), "danmuList")
  if !@scan.js_is_array(arr) && @scan.js_is_array(root) {
    arr = root
  }
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "d")
    let p_str = @scan.js_str_prop(it, "p")
    if text.length() == 0 || p_str.length() == 0 {
      continue
    }
    let (pos_ms, color_rgb, send_time, author, id, like_count) = parse_renren_p(
      p_str,
    )
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        color_rgb~,
        like_count~,
        send_time~,
        author~,
        text~,
      ),
    )
  }
  out
}

///|
pub fn parse_leshi_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.js_get(@scan.js_get(root, "data"), "list")
  if !@scan.js_is_array(arr) && @scan.js_is_array(root) {
    arr = root
  }
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let text = @scan.js_str_prop(it, "txt")
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "_id")
    let pos_ms = js_sec_prop_to_ms(it, "start")
    let placement = match @scan.js_int_prop(it, "position", 2) {
      1 => @model.PLACEMENT_TOP
      3 => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let cs = @scan.js_str_prop(it, "color")
    let color_rgb = if cs.length() > 0 {
      @model.parse_color_str(cs)
    } else {
      @model.COLOR_WHITE
    }
    let font_size = parse_leshi_font(@scan.js_str_prop(it, "font"))
    let ctime = js_i64_prop(it, "addtime")
    let send_time = if ctime > 0L { ctime } else { 0L }
    let uid_raw = @scan.js_str_prop(it, "uid")
    let author = if is_nonzero_digits(uid_raw) { uid_raw } else { "" }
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
fn push_maiduidui_js_item(
  it : @scan.JsVal,
  bucket_ms : UInt32,
  out : Array[@model.LiteRecord],
) -> Unit {
  let text = @scan.js_str_prop(it, "content")
  if text.length() == 0 {
    return
  }
  let id = @scan.js_str_prop(it, "uuid")
  let pos_ms = if @scan.js_has_prop(it, "times") {
    js_sec_prop_to_ms(it, "times")
  } else {
    bucket_ms
  }
  let mut color0 = -1
  let mut color1 = -1
  let cl = @scan.js_get(it, "colorList")
  if @scan.js_is_array(cl) {
    let cln = @scan.js_arr_len(cl)
    for j in 0..<cln {
      let h = @model.parse_hex_rgb_str(@scan.js_str(@scan.js_arr_get(cl, j)))
      if h >= 0 {
        if color0 < 0 {
          color0 = h
        } else if color1 < 0 {
          color1 = h
        }
      }
    }
  }
  let (fallback_color, fallback_opacity) = if color0 < 0 {
    let cs = @scan.js_str_prop(it, "color")
    if cs.length() > 0 {
      parse_color_with_alpha_flex(cs)
    } else {
      (@model.COLOR_WHITE, -1)
    }
  } else {
    (@model.COLOR_WHITE, -1)
  }
  let color_rgb = if color0 >= 0 {
    color0.reinterpret_as_uint()
  } else {
    fallback_color
  }
  let opacity = if color0 >= 0 { -1 } else { fallback_opacity }
  let grad_end_rgb = if color0 >= 0 && color1 >= 0 && color0 != color1 {
    color1
  } else {
    -1
  }
  let like_count = if @scan.js_has_prop(it, "likeNum") {
    @scan.js_int_prop(it, "likeNum", -1)
  } else {
    -1
  }
  let author = @scan.js_str_prop(it, "memberUuid")
  out.push(
    @model.LiteRecord::new(
      id~,
      position_ms=pos_ms,
      color_rgb~,
      grad_end_rgb~,
      opacity~,
      like_count~,
      author~,
      text~,
    ),
  )
}

///|
pub fn parse_maiduidui_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let data = @scan.js_get(root, "data")
  if @scan.js_is_array(data) {
    let n = @scan.js_arr_len(data)
    for i in 0..<n {
      let bkt = @scan.js_arr_get(data, i)
      let bucket_ms = js_sec_prop_to_ms(bkt, "times")
      let bl = @scan.js_get(bkt, "barrageList")
      if @scan.js_is_array(bl) {
        let m = @scan.js_arr_len(bl)
        for j in 0..<m {
          push_maiduidui_js_item(@scan.js_arr_get(bl, j), bucket_ms, out)
        }
      }
    }
    return out
  }
  let mut arr = @scan.js_get(root, "barrageList")
  if !@scan.js_is_array(arr) && @scan.js_is_array(root) {
    arr = root
  }
  if @scan.js_is_array(arr) {
    let n = @scan.js_arr_len(arr)
    for i in 0..<n {
      push_maiduidui_js_item(@scan.js_arr_get(arr, i), 0U, out)
    }
  }
  out
}

///|
pub fn parse_aiyifan_json_js(root : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let data = @scan.js_get(root, "data")
  let mut arr = @scan.js_get(data, "info")
  if !@scan.js_is_array(arr) {
    arr = @scan.js_get(data, "list")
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
    let text = @scan.js_str_prop(it, "contxt")
    if text.length() == 0 {
      continue
    }
    let id = @scan.js_str_prop(it, "guid")
    let pos_ms = js_sec_prop_to_ms(it, "second")
    let placement = match @scan.js_int_prop(it, "position", 0) {
      1 => @model.PLACEMENT_TOP
      2 => @model.PLACEMENT_BOTTOM
      _ => @model.PLACEMENT_SCROLL_RTL
    }
    let (color_rgb, opacity) = parse_hex_color_with_alpha(
      @scan.js_str_prop(it, "color"),
    )
    let like_count = if @scan.js_has_prop(it, "good") {
      @scan.js_int_prop(it, "good", -1)
    } else {
      -1
    }
    let uid = @scan.js_str_prop(it, "uid")
    let author = if uid != "0" { uid } else { "" }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb~,
        opacity~,
        like_count~,
        author~,
        text~,
      ),
    )
  }
  out
}
