// 西瓜视频（xigua / ixigua.com）弹幕 protobuf 适配器。
// 契约：proto/compat/ixigua/danmaku/v1/danmaku.proto —— 从官方 APK 9.8.2 生成类
// `VideoDanmaku.java` 的 writeTo() 逆向，字段号经线上 PB 样本 50 条核对（零未知）。
// 输入：/vapp/danmaku/page_list/v1/ format=proto 的原始响应字节（application/x-protobuf）。
// detect：顶层字段 1=repeated Danmaku（含字段 1/2/3 数字）+ 字段 101=base_resp，
// 与 GetDanmakuResponse（字段 4=data）和别的平台 PB 区分开。

///|
pub const XIGUA_PB_ID : String = "dan_any.adapter.xigua-pb"

///|
const XIGUA_PB_ADAPTER_VERSION : String = "0.1.0"

///|
/// xigua PB 适配器
#derive(Eq)
pub struct XiguaPbAdapter {
  media_id : String
}

///|
pub fn XiguaPbAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn XiguaPbAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
/// PB wire 字段（用于 detect 与原始 message 边界扫描）
priv struct PbField {
  number : Int
  wire : Int
  end : Int
  value_start : Int
}

///|
fn read_varint(bytes : Bytes, pos : Int) -> (Int64, Int) {
  let mut result : Int64 = 0L
  let mut shift = 0
  let mut p = pos
  while p < bytes.length() {
    if shift > 63 {
      return (0L, -1)
    }
    let b = bytes[p].to_int()
    result = result | ((b & 0x7F).to_int64() << shift)
    p += 1
    if (b & 0x80) == 0 {
      return (result, p)
    }
    shift += 7
  }
  (0L, -1)
}

///|
/// 扫描顶层字段（只支持 wire 0/1/2/5，遇到不支持类型停止）。
fn scan_fields(bytes : Bytes) -> Array[PbField] {
  let out : Array[PbField] = []
  let mut p = 0
  while p < bytes.length() {
    let (key, n0) = read_varint(bytes, p)
    if n0 < 0 {
      return out
    }
    let number = (key >> 3).to_int()
    let wire = (key & 7).to_int()
    let mut value_start = n0
    let mut end = n0
    if wire == 0 {
      let (_, n1) = read_varint(bytes, n0)
      if n1 < 0 { return out }
      end = n1
    } else if wire == 1 {
      end = n0 + 8
    } else if wire == 2 {
      let (len, n1) = read_varint(bytes, n0)
      if n1 < 0 { return out }
      value_start = n1
      end = n1 + len.to_int()
    } else if wire == 5 {
      end = n0 + 4
    } else {
      return out
    }
    if end > bytes.length() {
      return out
    }
    out.push({ number, wire, end, value_start })
    p = end
  }
  out
}

///|
/// 取 Bytes 切片（Bytes 无 subarray）。
fn slice(bytes : Bytes, start : Int, end : Int) -> Bytes {
  Bytes::from_array(Array::makei(end - start, i => bytes[start + i]))
}

///|
pub impl @adapter_api.DanmakuAdapter for XiguaPbAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: XIGUA_PB_ID, version: XIGUA_PB_ADAPTER_VERSION, platform: "xigua", carrier: "pb", format_version: None, source: None, }
}

pub impl @adapter_api.DanmakuAdapter for XiguaPbAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  let r : Result[Bool, Error] = {
    let fields = scan_fields(bytes)
    let mut has_data = false
    let mut has_base = false
    for f in fields {
      if f.number == 1 && f.wire == 2 {
        has_data = true
      }
      if f.number == 101 && f.wire == 2 {
        has_base = true
      }
    }
    if !has_data {
      Ok(false)
    } else {
      let mut first_ok = false
      for f in fields {
        if f.number == 1 && f.wire == 2 && !first_ok {
          let rec = slice(bytes, f.value_start, f.end)
          let inner = scan_fields(rec)
          let mut has1 = false
          let mut has2 = false
          let mut has3 = false
          for x in inner {
            if x.number == 1 { has1 = true }
            if x.number == 2 { has2 = true }
            if x.number == 3 { has3 = true }
          }
          first_ok = has1 && has2 && has3
        }
      }
      Ok(first_ok && has_base)
    }
  }
  match r {
    Ok(v) => v
    Err(_) => false
  }
}

///|
/// 从 Danmaku PB 消息里按字段号取原始值文本（用于未知/扩展字段的 raw 镜像）。
/// 已建模字段由生成类型直接读取，这里只把整条 message 的字段号→值串稳定表示。
fn raw_message_of(rec_bytes : Bytes) -> String {
  let fields = scan_fields(rec_bytes)
  let mut out = ""
  for f in fields {
    let val_text = if f.wire == 2 {
      @dan_any.hex_encode(slice(rec_bytes, f.value_start, f.end))
    } else if f.wire == 0 {
      let (v, _) = read_varint(rec_bytes, f.value_start)
      v.to_string()
    } else {
      @dan_any.hex_encode(slice(rec_bytes, f.value_start, f.end))
    }
    out = out + "\{f.number}:\{f.wire}:\{val_text};"
  }
  out
}

///|
fn ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.XIGUA_PLATFORM, payload_type, version: 1U, data: @utf8.encode(data) }
}

pub impl @adapter_api.DanmakuAdapter for XiguaPbAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  _idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let page : @xpb.DanmakuPageListResponse = try {
    @xpb.DanmakuPageListResponse::read(@lib.BytesReader::from_bytes(bytes))
  } catch {
    _ => raise @adapter_api.AdapterError::MalformedInput("PB 解码失败")
  }
  if page.base_resp != None && page.base_resp.unwrap().status_code != 0 {
    raise @adapter_api.AdapterError::MalformedInput("PB base_resp.status_code != 0")
  }
  // 有损产物重导入拒绝（私有字段 1001 或 dan_any="lossy"）
  @progress.begin_import_batch(page.data.length())
  for d in page.data {
    @progress.report_advance()
    if d.dan_any_lossy != "" || d.dan_any == @sem.XIGUA_LOSSY_FLAG {
      raise @adapter_api.AdapterError::LossyReimportRejected("xigua.pb 有损转换产物不允许反向还原")
    }
  }
  @progress.finish_import_batch()
  // 空字节/全 0xff 垃圾：生成 reader 会静默返回默认消息，显式拒绝
  if bytes.length() == 0 || (page.data.length() == 0 && page.base_resp == None && page.next_offset_time == 0 && !page.has_more) {
    raise @adapter_api.AdapterError::MalformedInput("PB 解码结果为空信封")
  }
  let doc_info = "next_offset_time=\{page.next_offset_time};has_more=\{page.has_more}"
  let notes : Array[String] = [
    "官方 APK 9.8.2 生成类逆向契约（无原始 .proto）；字段号经线上 PB 样本 50 条核对零未知",
    "offset_time 毫秒（page_list 游标 next_offset_time 同单位，实测 offset=300000 返回首条 300197）",
    "Web 恒滚动；APK position_type 枚举被编译期内联、线上全 0 → 不猜位置",
    "text_scale(float)/score/digg_count 无官方消费点 → 不进标准语义",
    "未知字段原样进 xigua.raw（PB 字段号→wire→值串稳定表示）",
  ]
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let top_fields = scan_fields(bytes)
  // 每条 Danmaku 的原始 message 字节（按顶层字段 1 顺序）
  let record_raws : Array[Bytes] = []
  for f in top_fields {
    if f.number == 1 && f.wire == 2 {
      record_raws.push(slice(bytes, f.value_start, f.end))
    }
  }
  let mut index = 0
  for d in page.data {
    let tag = "[\{index}]"
    let raw_bytes = if index < record_raws.length() {
      record_raws[index]
    } else {
      Bytes::from_array([])
    }
    // 反向转换器无损载体（私有字段 1000）：内嵌 DanmakuRecord 优先于 PB 原生字段
    if d.dan_any != "" {
      match @sem.decode_dan_any(d.dan_any) {
        @sem.DanAnyDecodeResult::Lossy =>
          raise @adapter_api.AdapterError::LossyReimportRejected("xigua.pb \{tag} 有损转换产物不允许反向还原")
        @sem.DanAnyDecodeResult::Invalid(reason) =>
          raise @adapter_api.AdapterError::MalformedInput("xigua.pb \{tag} \{reason}")
        @sem.DanAnyDecodeResult::Restored(restored) => {
          let origin_id = @identity.origin_id_v1(
            @sem.XIGUA_PLATFORM,
            media_id=if self.media_id != "" { self.media_id } else { d.item_id.to_string() },
            danmaku_id=if d.danmaku_id.to_string() == "0" { restored.id } else { d.danmaku_id.to_string() },
            author_id="",
          )
          let restored_tip : @v3.ExtensionPayload = {
            platform: @sem.XIGUA_PLATFORM,
            payload_type: @sem.XIGUA_EXT_RESTORED,
            version: 1U,
            data: @utf8.encode("{\"carrier\":\"dan_any\"}"),
          }
          let platform_id_ext = if d.danmaku_id != 0L {
            Some(@json_ext.make_platform_id_ext(@sem.XIGUA_PLATFORM, d.danmaku_id.to_string()))
          } else {
            None
          }
          origins.push({
            id: origin_id,
            platform: @sem.XIGUA_PLATFORM,
            format: "xigua.pb",
            source_media: Some({ platform: @sem.XIGUA_PLATFORM, media_id: if self.media_id != "" { self.media_id } else { d.item_id.to_string() } }),
            source_danmaku: Some({ domain: @sem.XIGUA_PLATFORM, id: d.danmaku_id.to_string() }),
            source_author: None,
            adapter_id: XIGUA_PB_ID,
            adapter_version: XIGUA_PB_ADAPTER_VERSION,
            fidelity: Some({
              byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
              semantic_fidelity: @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
              note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
            }),
            imported_at_ms: None,
            extensions: {
              let exts = [restored_tip, ext(@sem.XIGUA_EXT_RAW, raw_message_of(raw_bytes))]
              match platform_id_ext {
                Some(e) => exts.push(e)
                None => ()
              }
              exts
            },
          })
          links.push({
            record_id: restored.id,
            origins: [{
              origin_id,
              locator: Some({ locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()) }),
              raw: None,
            }],
          })
          records.push(restored)
          index += 1
          continue
        }
        @sem.DanAnyDecodeResult::Empty => ()
      }
    }
    let content = d.text
    if content.trim() == "" {
      losses.push({ field_path: "\{tag}.text", reason: "空文本弹幕已跳过，原始 PB 字节保留" })
      index += 1
      continue
    }
    let position_ms = match @sem.offset_i64_to_position_ms(d.offset_time) {
      Some(ms) => Some(ms)
      None => {
        losses.push({ field_path: "\{tag}.offset_time", reason: "offset_time 越界，时间置空" })
        None
      }
    }
    let color_argb = if d.text_color == "" {
      None
    } else {
      match @sem.text_color_to_argb(d.text_color) {
        Some(c) => Some(c)
        None => {
          losses.push({ field_path: "\{tag}.text_color", reason: "text_color 非法，颜色置空" })
          None
        }
      }
    }
    // 多色渐变 → 标准 TextGradient（2026-12-01 D9）。
    let gradient_color_argbs : Array[UInt32] = []
    for s in d.gradient_colors {
      match @sem.text_color_to_argb(s) {
        Some(c) => gradient_color_argbs.push(c)
        None => ()
      }
    }
    let gradient = @color.gradient_even(gradient_color_argbs)
    let src_id = d.danmaku_id.to_string()
    let author_id = match d.user_info {
      Some(ui) => ui.user_id.to_string()
      None => ""
    }
    let author : @v3.Author? = if author_id == "" || author_id == "0" {
      None
    } else {
      Some({ id: Some({ domain: @sem.XIGUA_PLATFORM, id: author_id }) })
    }
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None })
        None => None
      },
      author,
      classification: Some({ tags: [] }),
      appearance: Some({
        placement: @sem.placement_scroll(),
        font: Some({ size_px: None, color_argb, opacity: None, gradient, bold: None }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(content) }),
      send_time: None,
    }
    let record_id = src_id
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    let media = if self.media_id != "" { self.media_id } else { d.item_id.to_string() }
    let origin_id = @identity.origin_id_v1(
      @sem.XIGUA_PLATFORM,
      media_id=media,
      danmaku_id=src_id,
      author_id="",
    )
    let raw_ext = ext(@sem.XIGUA_EXT_RAW, raw_message_of(raw_bytes))
    let fidelity = if losses.iter().any(l => l.field_path.has_prefix(tag + ".") || l.field_path == tag) {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    let platform_id_ext = if src_id != "" && src_id != "0" {
      Some(@json_ext.make_platform_id_ext(@sem.XIGUA_PLATFORM, src_id))
    } else {
      None
    }
    origins.push({
      id: origin_id,
      platform: @sem.XIGUA_PLATFORM,
      format: "xigua.pb",
      source_media: Some({ platform: @sem.XIGUA_PLATFORM, media_id: media }),
      source_danmaku: Some({ domain: @sem.XIGUA_PLATFORM, id: src_id }),
      source_author: if author_id == "" || author_id == "0" { None } else { Some({ domain: @sem.XIGUA_PLATFORM, id: author_id }) },
      adapter_id: XIGUA_PB_ID,
      adapter_version: XIGUA_PB_ADAPTER_VERSION,
      fidelity: Some({ byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE, semantic_fidelity: fidelity, note: None }),
      imported_at_ms: None,
      extensions: {
        let exts = [raw_ext, ext(@sem.XIGUA_EXT_DOC, doc_info)]
        match platform_id_ext {
          Some(e) => exts.push(e)
          None => ()
        }
        exts
      },
    })
    links.push({
      record_id,
      origins: [{
        origin_id,
        locator: Some({ locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()) }),
        raw: None,
      }],
    })
    index += 1
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [{ sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes }],
    header: None,
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for XiguaPbAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for XiguaPbAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let media_id = @adapter_api.decode_media_id_import_option(
    @adapter_api.DanmakuAdapter::info(self).id,
    config,
  )
  let target = match media_id {
    Some(id) => XiguaPbAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
