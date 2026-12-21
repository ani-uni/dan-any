// v2/v3 raw 兼容：读取 ASS 尾部 ;RawPb / ;Raw / ;DanAnyV3 注释，生成 raw 注释。

///|
fn header_value(text : String, prefix : String) -> String? {
  for raw_line in text.split("\n") {
    let line = raw_line.trim().to_owned()
    if line.has_prefix(prefix) {
      return Some(line[prefix.length():].trim().to_owned())
    }
  }
  None
}

///|
fn decode_blob(value : String, compress_type : String, base_type : String) -> Bytes? {
  let bytes = match base_type {
    "base64" => try @base64.decode(value) catch { _ => return None }
    "base16384" | "base18384" => match decode_base16384(value) {
      Some(v) => v
      None => return None
    }
    _ => try @base64.decode(value) catch { _ => return None }
  }
  match compress_type {
    "zstd" =>
      match (try Some(@zstd.unzstd(bytes)) catch { _ => None }) {
        Some(v) => Some(v)
        None => return None
      }
    "brotli" =>
      match (try Some(@brotli.unbrotli(bytes)) catch { _ => None }) {
        Some(v) => Some(v)
        None => return None
      }
    _ =>
      match (try Some(@gzip.gunzip(bytes)) catch { _ => None }) {
        Some(v) => Some(v)
        None => return None
      }
  }
}

///|
fn mode_number(value : @jsonlib.Json) -> Double {
  match value {
    @jsonlib.Json::Number(n, ..) => n
    @jsonlib.Json::String(s) =>
      match s {
        "Bottom" => 1.0
        "Top" => 2.0
        "Reverse" => 3.0
        "Ext" => 4.0
        _ => 0.0
      }
    _ => 0.0
  }
}

///|
fn pool_number(value : @jsonlib.Json) -> Double {
  match value {
    @jsonlib.Json::Number(n, ..) => n
    @jsonlib.Json::String(s) =>
      match s {
        "Sub" => 1.0
        "Adv" => 2.0
        "Ix" => 3.0
        _ => 0.0
      }
    _ => 0.0
  }
}

///|
fn v2_item_from_extra(extra : Map[String, @jsonlib.Json]) -> @jsonlib.Json {
  let fields : Array[(String, @jsonlib.Json)] = []
  for (key, value) in extra {
    if key == "mode" {
      fields.push((key, @jsonlib.Json::number(mode_number(value))))
    } else if key == "pool" {
      fields.push((key, @jsonlib.Json::number(pool_number(value))))
    } else {
      fields.push((key, value))
    }
  }
  @json_ext.jobj(fields)
}

///|
fn normalize_v2_colors(batch : @v3.DanmakuBundle) -> @v3.DanmakuBundle {
  for record in batch.records {
    match record.data {
      Some(data) =>
        match data.appearance {
          Some(appearance) =>
            match appearance.font {
              Some(font) =>
                match font.color_argb {
                  Some(color) => font.color_argb = Some(color | 0xFF000000U)
                  None => ()
                }
              None => ()
            }
          None => ()
        }
      None => ()
    }
  }
  batch
}

///|
fn restore_v2_pb(
  text : String,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle? {
  let pb_text = match header_value(text, ";RawPb:") {
    Some(v) => v
    None => return None
  }
  let conf_text = header_value(text, ";RawConf:")
  if conf_text is None {
    return None
  }
  let compress = match header_value(text, ";RawCompressType:") {
    Some(v) => v
    None => "gzip"
  }
  let base = match header_value(text, ";RawBaseType:") {
    Some(v) => v
    None => "base64"
  }
  let raw = match decode_blob(pb_text, compress, base) {
    Some(v) => v
    None => return None
  }
  let adapter : &@adapter_api.DanmakuAdapter = @v2pb.DanuniV2PbAdapter::new()
  match (try Some(adapter.import_bytes(raw, idp)) catch { _ => None }) {
    Some(batch) => Some(normalize_v2_colors(batch))
    None => None
  }
}

///|
fn restore_old_raw(
  text : String,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle? {
  let raw_text = match header_value(text, ";Raw:") {
    Some(v) => v
    None => return None
  }
  let compress = match header_value(text, ";RawCompressType:") {
    Some(v) => v
    None => "gzip"
  }
  let base = match header_value(text, ";RawBaseType:") {
    Some(v) => v
    None => "base64"
  }
  let decoded = match decode_blob(raw_text, compress, base) {
    Some(v) => v
    None => return None
  }
  let json_text = try @utf8.decode(decoded) catch { _ => return None }
  let parsed = try @jsonlib.parse(json_text) catch { _ => return None }
  let root = match parsed {
    @jsonlib.Json::Object(m) => m
    _ => return None
  }
  let list = match root.get("list") {
    Some(@jsonlib.Json::Array(items)) => items
    _ => return None
  }
  if list.length() == 0 {
    return None
  }
  let first = list[0]
  let has_extra = match first {
    @jsonlib.Json::Object(m) =>
      match m.get("extra") {
        Some(@jsonlib.Json::Object(_)) => true
        _ => false
      }
    _ => false
  }
  if has_extra {
    let items : Array[@jsonlib.Json] = []
    for item in list {
      match item {
        @jsonlib.Json::Object(m) =>
          match m.get("extra") {
            Some(@jsonlib.Json::Object(extra)) => items.push(v2_item_from_extra(extra))
            _ => ()
          }
        _ => ()
      }
    }
    if items.length() == 0 {
      return None
    }
    let json = @jsonlib.Json::array(items).stringify()
    let adapter : &@adapter_api.DanmakuAdapter = @v2json.DanuniV2JsonAdapter::new()
    return match (try Some(adapter.import_bytes(@utf8.encode(json), idp)) catch { _ => None }) {
      Some(batch) => Some(normalize_v2_colors(batch))
      None => None
    }
  }
  restore_biliy_raw(root, list, bytes, idp)
}

///|
fn restore_biliy_raw(
  root : Map[String, @jsonlib.Json],
  list : Array[@jsonlib.Json],
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle? {
  let font_sizes : Array[UInt] = [25U, 25U, 36U]
  match root.get("config") {
    Some(@jsonlib.Json::Object(config)) =>
      match config.get("fontSize") {
        Some(@jsonlib.Json::Array(sizes)) =>
          for i in 0..<sizes.length() {
            if i < 3 {
              match sizes[i] {
                @jsonlib.Json::Number(n, ..) => font_sizes[i] = n.to_uint()
                _ => ()
              }
            }
          }
        _ => ()
      }
    _ => ()
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let origin_tracker = @identity.DigestOriginTracker::new()
  for item in list {
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => continue
    }
    let time = match map.get("time") {
      Some(@jsonlib.Json::Number(n, ..)) => n
      _ => continue
    }
    let content = match map.get("content") {
      Some(@jsonlib.Json::String(s)) => s
      _ => continue
    }
    let type_num = match map.get("type") {
      Some(@jsonlib.Json::Number(n, ..)) => n.to_int()
      _ => 1
    }
    let placement = match type_num {
      2 => @v3.Placement::PLACEMENT_BOTTOM
      3 => @v3.Placement::PLACEMENT_TOP
      _ => @v3.Placement::PLACEMENT_SCROLL_RTL
    }
    let font_index = match map.get("fontSizeType") {
      Some(@jsonlib.Json::Number(n, ..)) => n.to_int()
      _ => 1
    }
    let size_px = if font_index >= 0 && font_index < font_sizes.length() {
      font_sizes[font_index]
    } else {
      25U
    }
    let color = match map.get("color") {
      Some(@jsonlib.Json::Object(color_map)) => {
        let r = match color_map.get("r") {
          Some(@jsonlib.Json::Number(n, ..)) => n.to_int()
          _ => 255
        }
        let g = match color_map.get("g") {
          Some(@jsonlib.Json::Number(n, ..)) => n.to_int()
          _ => 255
        }
        let b = match color_map.get("b") {
          Some(@jsonlib.Json::Number(n, ..)) => n.to_int()
          _ => 255
        }
        0xFF000000U | (r.reinterpret_as_uint() << 16) | (g.reinterpret_as_uint() << 8) | b.reinterpret_as_uint()
      }
      Some(@jsonlib.Json::Number(n, ..)) => 0xFF000000U | (n.to_uint() & 0x00FFFFFFU)
      _ => 0xFFFFFFFFU
    }
    let position = (time * 1000.0).round()
    if position < 0.0 || position > 4294967295.0 {
      continue
    }
    let record = build_record(
      idp,
      content,
      placement,
      position.to_uint(),
      size_px,
      color,
      100U,
      false,
      None,
    )
    let origin_id = @identity.origin_id_v1(
      ASS_PLATFORM,
      danmaku_id=origin_tracker.next_fallback_danmaku_id(
        record.content_digest.unwrap(),
      ),
    )
    origins.push({
      id: origin_id,
      meta_index: 0U,
      source_danmaku: None,
      source_author: None,
      fidelity: None,
      imported_at_ms: None,
      extensions: [
        { payload_type: "ass.v2raw", data: @utf8.encode(item.stringify()) },
      ],
      platform_id: "",
    })
    links.push({
      record_id: record.id,
      origins: [{ origin_id, locator: None, raw: None }],
    })
    records.push(record)
  }
  if records.length() == 0 {
    return None
  }
  Some({
    records,
    origins,
    origin_links: links,
    attachments: [{ sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes }],
    preservation: Some({
      field_losses: [
        { field_path: "send_time", reason: "v2 old raw 不携带发送墙钟时间" },
      ],
      note: Some("从 v2 ASS old raw 恢复"),
    }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [
      {
        platform: ASS_PLATFORM,
        format: ASS_PLATFORM + ".ass.v2raw",
        source_media: None,
        adapter_id: ASS_ADAPTER_ID,
        adapter_version: ASS_ADAPTER_VERSION,
        default_fidelity: Some({
          byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
          semantic_fidelity: @v3.FIDELITY_PARTIAL,
          note: Some("从 v2 old raw（biliy）恢复；字号/类型按原字段"),
        }),
        extensions: [],
      },
    ],
  })
}

///| 优先读取 v3 raw，其次 v2 ;RawPb，最后旧 ;Raw。无 raw 返回 None。
pub fn restore_raw_ass(
  text : String,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle? {
  let v3_text = match header_value(text, ";DanAnyV3:") {
    Some(v) => v
    None => ""
  }
  if v3_text.length() > 0 {
    let compress = match header_value(text, ";DanAnyV3CompressType:") {
      Some(v) => v
      None => "zstd"
    }
    let base = match header_value(text, ";DanAnyV3BaseType:") {
      Some(v) => v
      None => "base64"
    }
    match decode_blob(v3_text, compress, base) {
      Some(raw) =>
        match (try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(raw)) catch {
          _ => return restore_v2_pb(text, idp)
        }) {
          batch => return Some(batch)
        }
      None => ()
    }
  }
  match restore_v2_pb(text, idp) {
    Some(batch) => return Some(batch)
    None => ()
  }
  restore_old_raw(text, bytes, idp)
}

///| 生成 v3 raw + v2 兼容 raw 注释行。
pub fn build_raw_lines(batch : @v3.DanmakuBundle) -> Array[String] {
  let lines : Array[String] = []
  let buf : @buffer.Buffer = Buffer()
  let wrote = try {
    batch.write(buf)
    true
  } catch {
    _ => false
  }
  if !wrote {
    return lines
  }
  let v3_blob = @base64.encode(@zstd.zstd(buf.to_bytes()))
  lines.push(";DanAnyV3CompressType: zstd")
  lines.push(";DanAnyV3BaseType: base64")
  lines.push(";DanAnyV3: \{v3_blob}")
  let transformer : &@adapter_api.DanmakuTransformer = @v2pb.DanuniV2PbTransformer::new()
  let v2_bytes : Bytes = try transformer.export_bytes(batch) catch {
    _ => Bytes::make(0, b'\x00')
  }
  if v2_bytes.length() > 0 {
    let conf = "{\"config\":{},\"context\":{\"filename\":\"unknown\",\"title\":\"unknown\"}}"
    let conf_blob = @base64.encode(@zstd.zstd(@utf8.encode(conf)))
    let pb_blob = @base64.encode(@zstd.zstd(v2_bytes))
    lines.push(";RawCompressType: zstd")
    lines.push(";RawBaseType: base64")
    lines.push(";RawConf: \{conf_blob}")
    lines.push(";RawPb: \{pb_blob}")
  }
  lines
}
