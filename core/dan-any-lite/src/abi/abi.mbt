// Lite binary frame protocol & JS record marshaling.

///|
pub const LITE_ABI_VERSION : Int32 = 2

///|
pub const LITE_OP_IMPORT_SOA : Int32 = 1

///|
pub const LITE_OP_EXPORT_FROM_SOA : Int32 = 2

///|
pub const LITE_OP_TRANSCODE : Int32 = 3

///|
pub const LITE_OP_DETECT : Int32 = 4

///|
pub const LITE_OP_PROCESS_SOA : Int32 = 5

///|
pub const LITE_OP_ALIGN_MERGE_SOA : Int32 = 6

///|
pub const LITE_OP_VERIFY_WATERMARK : Int32 = 7

///|
pub const LITE_OP_STRIP_WATERMARK : Int32 = 8

///|
pub const LITE_OP_PROCESS_SOA_WITH_REPORT : Int32 = 9

///|
pub const LITE_OP_ANALYTICS : Int32 = 10

///|
pub const LITE_OP_CONVERT_SCRIPT_SOA : Int32 = 11

///|
pub const LITE_OP_ALIGN_BATCHES_SOA : Int32 = 12

///|
pub const LITE_OP_CURATE_BATCHES_SOA : Int32 = 13

///|
fn read_u16_le(b : Bytes, off : Int32) -> Int32 {
  b[off].to_int() | (b[off + 1].to_int() << 8)
}

///|
fn read_u32_le(b : Bytes, off : Int32) -> Int32 {
  b[off].to_int() |
  (b[off + 1].to_int() << 8) |
  (b[off + 2].to_int() << 16) |
  (b[off + 3].to_int() << 24)
}

///|
fn unpack_frame(
  frame : Bytes,
) -> Result[(String, String, Bytes, Bytes), String] {
  let n = frame.length()
  if n < 8 {
    return Err("lite frame too short")
  }
  let mut off = 0
  let a_len = read_u16_le(frame, off)
  off += 2
  if a_len < 0 || off + a_len + 2 > n {
    return Err("lite frame truncated at strA")
  }
  let str_a = @model.decode_utf8_lossy(frame, off, off + a_len)
  off += a_len
  let b_len = read_u16_le(frame, off)
  off += 2
  if b_len < 0 || off + b_len + 4 > n {
    return Err("lite frame truncated at strB")
  }
  let str_b = @model.decode_utf8_lossy(frame, off, off + b_len)
  off += b_len
  let opts_len = read_u32_le(frame, off)
  off += 4
  if opts_len < 0 || off + opts_len > n {
    return Err("lite frame truncated at opts")
  }
  let opts = if opts_len > 0 {
    frame[off:off + opts_len].to_owned()
  } else {
    Bytes::make(0, b'\x00')
  }
  off += opts_len
  let payload = if off < n {
    frame[off:n].to_owned()
  } else {
    Bytes::make(0, b'\x00')
  }
  Ok((str_a, str_b, opts, payload))
}

///|
fn write_u32_le(buf : Buffer, v : Int32) -> Unit {
  buf.write_byte((v & 0xFF).to_byte())
  buf.write_byte(((v >> 8) & 0xFF).to_byte())
  buf.write_byte(((v >> 16) & 0xFF).to_byte())
  buf.write_byte(((v >> 24) & 0xFF).to_byte())
}

///|
pub fn process_soa(soa_bytes : Bytes, opts_bytes : Bytes) -> Bytes {
  let records = @model.decode_soa(soa_bytes)
  let opts = @process.parse_process_options(opts_bytes)
  @model.encode_soa(@process.process_lite(records, opts))
}

///|
pub fn process_soa_with_report(soa_bytes : Bytes, opts_bytes : Bytes) -> Bytes {
  let records = @model.decode_soa(soa_bytes)
  let opts = @process.parse_process_options(opts_bytes)
  let (out, report) = @process.process_lite_with_report(records, opts)
  let soa = @model.encode_soa(out)
  let report_bytes = @utf8.encode(@process.encode_process_report_json(report))
  let buf = Buffer(capacity=4 + soa.length() + report_bytes.length())
  write_u32_le(buf, soa.length())
  buf.write_bytesview(soa[:])
  buf.write_bytesview(report_bytes[:])
  buf.to_bytes()
}

///|
pub fn pack_soa_batches(
  batches : Array[Array[@model.LiteRecord]],
) -> Bytes {
  let encoded : Array[Bytes] = []
  let mut total = 4
  for batch in batches {
    let soa = @model.encode_soa(batch)
    encoded.push(soa)
    total += 4 + soa.length()
  }
  let buf = Buffer(capacity=total)
  write_u32_le(buf, encoded.length())
  for soa in encoded {
    write_u32_le(buf, soa.length())
    buf.write_bytesview(soa[:])
  }
  buf.to_bytes()
}

///|
pub fn unpack_soa_batches(
  packed_batches : Bytes,
) -> Result[Array[Array[@model.LiteRecord]], String] {
  let n = packed_batches.length()
  if n < 4 {
    return Err("lite packed batches too short")
  }
  let count = read_u32_le(packed_batches, 0)
  if count < 0 || count > n {
    return Err("lite packed batches count invalid")
  }
  let batches : Array[Array[@model.LiteRecord]] = []
  let mut off = 4
  for _ in 0..<count {
    if off + 4 > n {
      return Err("lite packed batches header truncated")
    }
    let len = read_u32_le(packed_batches, off)
    off += 4
    if len < 0 || off + len > n {
      return Err("lite packed batches body truncated")
    }
    batches.push(@model.decode_soa(packed_batches[off:off + len].to_owned()))
    off += len
  }
  Ok(batches)
}

///|
pub fn align_merge_packed(
  packed_batches : Bytes,
  opts_bytes : Bytes,
) -> Result[Bytes, String] {
  let batches = match unpack_soa_batches(packed_batches) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let opts = @process.parse_align_options(opts_bytes)
  Ok(@model.encode_soa(@process.align_and_merge_lite(batches, opts)))
}

///|
pub fn analytics_records(
  records : Array[@model.LiteRecord],
  method_ : String,
  opts_bytes : Bytes,
) -> Result[String, String] {
  @analytics.run_analytics_lite(records, method_, opts_bytes)
}

///|
pub fn analytics_soa(
  soa_bytes : Bytes,
  method_ : String,
  opts_bytes : Bytes,
) -> Result[String, String] {
  @analytics.run_analytics_lite(@model.decode_soa(soa_bytes), method_, opts_bytes)
}

///|
pub fn convert_script_soa(soa_bytes : Bytes, opts_bytes : Bytes) -> Bytes {
  @model.encode_soa(
    @process.convert_script_lite(@model.decode_soa(soa_bytes), opts_bytes),
  )
}

///|
pub fn convert_script_text(
  text : String,
  direction : String,
  custom_raw : String,
  regional~ : Bool = false,
) -> String {
  let custom_entries = if custom_raw.length() > 0 {
    @process.parse_custom_pairs(custom_raw)
  } else {
    []
  }
  @process.convert_script_text_lite(
    text,
    direction,
    custom_entries~,
    regional~,
  )
}

///|
pub fn align_batches_packed(
  packed_batches : Bytes,
  opts_bytes : Bytes,
) -> Result[Bytes, String] {
  let batches = match unpack_soa_batches(packed_batches) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let (aligned, estimates) = @process.align_batches_lite(
    batches,
    @process.parse_align_options(opts_bytes),
  )
  let packed = pack_soa_batches(aligned)
  let estimates_json = @utf8.encode(@process.encode_align_estimates_json(estimates))
  let buf = Buffer(capacity=4 + packed.length() + estimates_json.length())
  write_u32_le(buf, packed.length())
  buf.write_bytesview(packed[:])
  buf.write_bytesview(estimates_json[:])
  Ok(buf.to_bytes())
}

///|
pub fn curate_batches_packed(
  packed_batches : Bytes,
  opts_bytes : Bytes,
  time_tolerance_ms : UInt,
  apply_alignment : Bool,
) -> Result[Bytes, String] {
  let batches = match unpack_soa_batches(packed_batches) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let (result, report_json) = @process.curate_lite_json(
    batches,
    @process.parse_align_options(opts_bytes),
    time_tolerance_ms,
    apply_alignment,
  )
  let packed = pack_soa_batches(result)
  let report_bytes = @utf8.encode(report_json)
  let buf = Buffer(capacity=4 + packed.length() + report_bytes.length())
  write_u32_le(buf, packed.length())
  buf.write_bytesview(packed[:])
  buf.write_bytesview(report_bytes[:])
  Ok(buf.to_bytes())
}

///|
fn parse_u32_decimal(s : String) -> UInt {
  let b = @utf8.encode(s)
  let mut acc : UInt = 0U
  for i in 0..<b.length() {
    let c = b[i].to_int()
    if c < 48 || c > 57 {
      return acc
    }
    let digit = (c - 48).reinterpret_as_uint()
    if acc > 429496729U {
      return 4294967295U
    }
    let next = acc * 10U + digit
    if next < acc {
      return 4294967295U
    }
    acc = next
  }
  acc
}

///|
pub fn verify_watermark_soa(
  soa_bytes : Bytes,
  secret : String,
  expected_resource_key : String,
) -> String {
  let records = @model.decode_soa(soa_bytes)
  let expected = if expected_resource_key.length() > 0 {
    Some(expected_resource_key)
  } else {
    None
  }
  @process.verify_watermark_lite(records, secret, expected)
}

///|
pub fn strip_watermark_soa(soa_bytes : Bytes) -> Bytes {
  let records = @model.decode_soa(soa_bytes)
  @model.encode_soa(@process.strip_watermark_lite(records))
}

///|
fn opts_value(opts_bytes : Bytes, key : String) -> String? {
  let n = opts_bytes.length()
  let mut ls = 0
  let mut found : String? = None
  let prefix = "\{key}="
  for i in 0..<=n {
    if i == n || opts_bytes[i] == b'\n' {
      let mut le = i
      if le > ls && opts_bytes[le - 1] == b'\r' {
        le -= 1
      }
      if le > ls {
        let line = @model.decode_utf8_lossy(opts_bytes, ls, le)
        if line.has_prefix(prefix) {
          found = Some(line[prefix.length():].to_owned())
        }
      }
      ls = i + 1
    }
  }
  found
}

///|
pub fn opts_allow_lossy_reimport(opts_bytes : Bytes) -> Bool {
  match opts_value(opts_bytes, "allow_lossy_reimport") {
    Some(v) => v == "1" || v == "true"
    None => false
  }
}

///|
pub fn handle_lite_op(op : Int32, frame : Bytes) -> Result[Bytes, String] {
  let (str_a, str_b, opts_bytes, payload) = match unpack_frame(frame) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match op {
    1 =>
      match
        @adapters.import_lite_bytes(
          payload,
          str_a,
          allow_lossy_reimport=opts_allow_lossy_reimport(opts_bytes),
        ) {
        Ok(records) => Ok(@model.encode_soa(records))
        Err(e) => Err(e)
      }
    2 => {
      let records = @model.decode_soa(payload)
      let opts = @model.parse_export_options(opts_bytes)
      @exporters.export_lite(records, str_b, opts)
    }
    3 => {
      let mut records = match
        @adapters.import_lite_bytes(
          payload,
          str_a,
          allow_lossy_reimport=opts_allow_lossy_reimport(opts_bytes),
        ) {
        Ok(r) => r
        Err(e) => return Err(e)
      }
      if @process.has_process_options(opts_bytes) {
        records = @process.process_lite(
          records,
          @process.parse_process_options(opts_bytes),
        )
      }
      let opts = @model.parse_export_options(opts_bytes)
      @exporters.export_lite(records, str_b, opts)
    }
    4 => {
      let id = @adapters.detect_lite(payload, str_a, str_b)
      Ok(@utf8.encode(id))
    }
    5 => Ok(process_soa(payload, opts_bytes))
    6 => align_merge_packed(payload, opts_bytes)
    7 => Ok(@utf8.encode(verify_watermark_soa(payload, str_a, str_b)))
    8 => Ok(strip_watermark_soa(payload))
    9 => Ok(process_soa_with_report(payload, opts_bytes))
    10 =>
      match analytics_soa(payload, str_a, opts_bytes) {
        Ok(json) => Ok(@utf8.encode(json))
        Err(e) => Err(e)
      }
    11 => Ok(convert_script_soa(payload, opts_bytes))
    12 => align_batches_packed(payload, opts_bytes)
    13 =>
      curate_batches_packed(
        payload,
        opts_bytes,
        parse_u32_decimal(str_a),
        str_b == "1",
      )
    _ => Err("unknown lite op: \{op}")
  }
}

///|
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
      r.source_tag,
      r.flags.reinterpret_as_int(),
    )
  }
  arr
}

///|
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
    let placement = @scan.js_int_prop(
      it,
      "placement",
      @model.PLACEMENT_SCROLL_RTL,
    )
    let color_rgb = (@scan.js_int_prop(it, "colorRgb", 0xFFFFFF) & 0xFFFFFF).reinterpret_as_uint()
    let grad_end_rgb = @scan.js_int_prop(it, "gradEndRgb", -1)
    let like_count = @scan.js_int_prop(it, "likeCount", -1)
    let font_size = @scan.js_int_prop(it, "fontSize", @model.DEFAULT_FONT_SIZE)
    let opacity = @scan.js_int_prop(it, "opacity", -1)
    let send_time = @scan.js_f64_prop(it, "sendTime", 0.0).to_int64()
    let author = @scan.js_str_prop(it, "author")
    let text = @scan.js_str_prop(it, "text")
    let source_tag = {
      let camel = @scan.js_str_prop(it, "sourceTag")
      if camel.length() > 0 {
        camel
      } else {
        @scan.js_str_prop(it, "source_tag")
      }
    }
    let flags = @scan.js_int_prop(it, "flags", 0).reinterpret_as_uint()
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
        source_tag~,
        flags~,
      ),
    )
  }
  out
}

///|
pub fn js_to_batches(arr : @scan.JsVal) -> Array[Array[@model.LiteRecord]] {
  let out : Array[Array[@model.LiteRecord]] = []
  if !@scan.js_is_array(arr) {
    return out
  }
  let n = @scan.js_arr_len(arr)
  for i in 0..<n {
    out.push(js_to_records(@scan.js_arr_get(arr, i)))
  }
  out
}

///|
pub fn batches_to_js(batches : Array[Array[@model.LiteRecord]]) -> @scan.JsVal {
  let n = batches.length()
  let arr = @scan.js_new_array(n)
  for i in 0..<n {
    @scan.js_arr_set(arr, i, records_to_js(batches[i]))
  }
  arr
}

///|
pub fn detect_lite(
  bytes : Bytes,
  filename : String,
  content_type : String,
) -> String {
  @adapters.detect_lite(bytes, filename, content_type)
}

///|
pub fn import_lite_bytes(
  bytes : Bytes,
  adapter_id : String,
  allow_lossy_reimport~ : Bool = false,
) -> Result[Array[@model.LiteRecord], String] {
  @adapters.import_lite_bytes(bytes, adapter_id, allow_lossy_reimport~)
}

///|
pub fn import_lite_object(
  root : @scan.JsVal,
  adapter_id : String,
  allow_lossy_reimport~ : Bool = false,
) -> Result[Array[@model.LiteRecord], String] {
  @adapters.import_lite_object(root, adapter_id, allow_lossy_reimport~)
}

///|
pub fn export_lite(
  records : Array[@model.LiteRecord],
  target_adapter_id : String,
  opts_bytes : Bytes,
) -> Result[Bytes, String] {
  @exporters.export_lite(
    records,
    target_adapter_id,
    @model.parse_export_options(opts_bytes),
  )
}

///|
pub fn export_lite_js_records(
  records_js : @scan.JsVal,
  target_adapter_id : String,
  opts_bytes : Bytes,
) -> Result[Bytes, String] {
  let opts = @model.parse_export_options(opts_bytes)
  if opts.embed_mode == "embed" {
    return Err(@exporters.EMBED_MODE_UNSUPPORTED_ERR)
  }
  match @exporters.export_js_records_fast(records_js, target_adapter_id, opts) {
    Some(bytes) => Ok(bytes)
    None =>
      @exporters.export_lite(js_to_records(records_js), target_adapter_id, opts)
  }
}

///|
pub fn encode_soa(records : Array[@model.LiteRecord]) -> Bytes {
  @model.encode_soa(records)
}

///|
pub fn decode_soa(bytes : Bytes) -> Array[@model.LiteRecord] {
  @model.decode_soa(bytes)
}
