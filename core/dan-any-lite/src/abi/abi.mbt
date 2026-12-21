// Lite binary frame protocol & JS record marshaling.

pub const LITE_ABI_VERSION : Int = 1

pub const LITE_OP_IMPORT_SOA : Int = 1

pub const LITE_OP_EXPORT_FROM_SOA : Int = 2

pub const LITE_OP_TRANSCODE : Int = 3

pub const LITE_OP_DETECT : Int = 4

fn read_u16_le(b : Bytes, off : Int) -> Int {
  b[off].to_int() | (b[off + 1].to_int() << 8)
}

fn read_u32_le(b : Bytes, off : Int) -> Int {
  b[off].to_int() |
  (b[off + 1].to_int() << 8) |
  (b[off + 2].to_int() << 16) |
  (b[off + 3].to_int() << 24)
}

fn unpack_frame(frame : Bytes) -> Result[(String, String, Bytes, Bytes), String] {
  let n = frame.length()
  if n < 8 {
    return Err("lite frame too short")
  }
  let mut off = 0
  let a_len = read_u16_le(frame, off)
  off += 2
  if off + a_len + 2 > n {
    return Err("lite frame truncated at strA")
  }
  let str_a = @model.decode_utf8_lossy(frame, off, off + a_len)
  off += a_len
  let b_len = read_u16_le(frame, off)
  off += 2
  if off + b_len + 4 > n {
    return Err("lite frame truncated at strB")
  }
  let str_b = @model.decode_utf8_lossy(frame, off, off + b_len)
  off += b_len
  let opts_len = read_u32_le(frame, off)
  off += 4
  if opts_len < 0 || off + opts_len > n {
    return Err("lite frame truncated at opts")
  }
  let opts = if opts_len > 0 { frame[off:off + opts_len].to_owned() } else { Bytes::make(0, b'\x00') }
  off += opts_len
  let payload = if off < n { frame[off:n].to_owned() } else { Bytes::make(0, b'\x00') }
  Ok((str_a, str_b, opts, payload))
}

pub fn handle_lite_op(op : Int, frame : Bytes) -> Result[Bytes, String] {
  let (str_a, str_b, opts_bytes, payload) = match unpack_frame(frame) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match op {
    1 => {
      match @adapters.import_lite_bytes(payload, str_a) {
        Ok(records) => Ok(@model.encode_soa(records))
        Err(e) => Err(e)
      }
    }
    2 => {
      let records = @model.decode_soa(payload)
      let opts = @model.parse_export_options(opts_bytes)
      @exporters.export_lite(records, str_b, opts)
    }
    3 => {
      let records = match @adapters.import_lite_bytes(payload, str_a) {
        Ok(r) => r
        Err(e) => return Err(e)
      }
      let opts = @model.parse_export_options(opts_bytes)
      @exporters.export_lite(records, str_b, opts)
    }
    4 => {
      let id = @adapters.detect_lite(payload, str_a, str_b)
      Ok(@utf8.encode(id))
    }
    _ => Err("unknown lite op: \{op}")
  }
}

pub fn records_to_js(records : Array[@model.LiteRecord]) -> @scan.JsVal {
  let n = records.length()
  let arr = @scan.js_new_array(n)
  for i in 0..<n {
    let r = records[i]
    @scan.js_arr_set_record(
      arr,
      i,
      r.id,
      r.position_ms.reinterpret_as_int(),
      r.placement,
      r.color_rgb.reinterpret_as_int(),
      r.grad_end_rgb,
      r.like_count,
      r.font_size,
      r.opacity,
      r.send_time.to_double(),
      r.author,
      r.text,
    )
  }
  arr
}

pub fn js_to_records(arr : @scan.JsVal) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    let it = @scan.js_arr_get(arr, i)
    let id = @scan.js_str_prop(it, "id")
    let pos_ms = @scan.js_int_prop(it, "positionMs", 0).reinterpret_as_uint()
    let placement = @scan.js_int_prop(it, "placement", @model.MODE_SCROLL)
    let color_rgb = (@scan.js_int_prop(it, "colorRgb", 0xFFFFFF) & 0xFFFFFF).reinterpret_as_uint()
    let grad_end_rgb = @scan.js_int_prop(it, "gradEndRgb", -1)
    let like_count = @scan.js_int_prop(it, "likeCount", -1)
    let font_size = @scan.js_int_prop(it, "fontSize", @model.DEFAULT_FONT_SIZE)
    let opacity = @scan.js_int_prop(it, "opacity", -1)
    let send_time = @scan.js_f64_prop(it, "sendTime", 0.0).to_int64()
    let author = @scan.js_str_prop(it, "author")
    let text = @scan.js_str_prop(it, "text")
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        placement~,
        color_rgb~,
        grad_end_rgb~,
        like_count~,
        font_size~,
        opacity~,
        send_time~,
        author~,
        text~,
      ),
    )
  }
  out
}

pub fn detect_lite(bytes : Bytes, filename : String, content_type : String) -> String {
  @adapters.detect_lite(bytes, filename, content_type)
}

pub fn import_lite_bytes(
  bytes : Bytes,
  adapter_id : String,
) -> Result[Array[@model.LiteRecord], String] {
  @adapters.import_lite_bytes(bytes, adapter_id)
}

pub fn import_lite_object(
  root : @scan.JsVal,
  adapter_id : String,
) -> Result[Array[@model.LiteRecord], String] {
  @adapters.import_lite_object(root, adapter_id)
}

pub fn export_lite(
  records : Array[@model.LiteRecord],
  target_adapter_id : String,
  opts_bytes : Bytes,
) -> Result[Bytes, String] {
  @exporters.export_lite(records, target_adapter_id, @model.parse_export_options(opts_bytes))
}

pub fn export_lite_js_records(
  records_js : @scan.JsVal,
  target_adapter_id : String,
  opts_bytes : Bytes,
) -> Result[Bytes, String] {
  let opts = @model.parse_export_options(opts_bytes)
  match @exporters.export_js_records_fast(records_js, target_adapter_id, opts) {
    Some(bytes) => Ok(bytes)
    None => @exporters.export_lite(js_to_records(records_js), target_adapter_id, opts)
  }
}

pub fn encode_soa(records : Array[@model.LiteRecord]) -> Bytes {
  @model.encode_soa(records)
}

pub fn decode_soa(bytes : Bytes) -> Array[@model.LiteRecord] {
  @model.decode_soa(bytes)
}
