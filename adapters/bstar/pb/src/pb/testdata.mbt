// bstar PB 测试数据与辅助：真实线上样本 + 跨格式记录。

///|
pub let real_sample_hex : String = "0a41088088e0a0eb9edc3d10afdc0e1801201928ffffff07320866643139333537303a04323333334098e1849f064805621133343734353632373032313134393138340a3f088090a0fde795f337108d8b131801201928ffffff07320839393566633930383a027869409fa4879c06480562113331343638373732323532393737313532"

///|
fn decode_hex(s : String) -> Bytes {
  match @dan_any.hex_decode(s) {
    Some(b) => b
    None => Bytes::from_array([])
  }
}

///|
pub fn real_sample() -> Bytes {
  decode_hex(real_sample_hex)
}

///|
pub fn read_reply(bytes : Bytes) -> @bilidm.DmSegMobileReply raise {
  @bilidm.DmSegMobileReply::read(@lib.BytesReader::from_bytes(bytes))
}

///|
pub fn import_pb(bytes : Bytes) -> @v3.ImportBatch raise {
  @adapter_api.DanmakuAdapter::import_bytes(
    BstarPbAdapter::new(),
    bytes,
    @identity.DeterministicRecordIdProvider::new(1690000000000L),
  )
}

///|
/// 手工构造标准记录（跨格式导出测试用）。
pub fn synth_record() -> @v3.DanmakuRecord raise {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 4321U, duration_ms: None }),
    author: Some({ id: Some({ domain: "bstar", id: "cafebabe" }) }),
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_RTL,
      font: Some({ size_px: Some(25U), color_argb: Some(4294967295U), opacity: None, gradient: None, bold: None }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("跨格式弹幕") }),
    send_time: Some({ seconds: 1700000001L, nanos: 0 }),
  }
  {
    id: "bstar-synth-1",
    data: Some(data),
    content_digest: Some(@digest.semantic_digest(data)),
  }
}

///|
/// 富语义记录：非 bili author domain + duration + nanos + TAG_PROTECTED + opacity。
/// 用于验证跨格式两跳往返不被 PB 投影静默降级。
pub fn synth_rich_record() -> @v3.DanmakuRecord raise {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 7777U, duration_ms: Some(500U) }),
    author: Some({ id: Some({ domain: "baha", id: "abc123" }) }),
    classification: Some({ tags: [@v3.Tag::TAG_PROTECTED] }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({ size_px: Some(36U), color_argb: Some(4294901760U), opacity: Some(80U), gradient: None, bold: Some(true) }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("富语义跨格式") }),
    send_time: Some({ seconds: 1700000002L, nanos: 123000000 }),
  }
  {
    id: "bstar-rich-1",
    data: Some(data),
    content_digest: Some(@digest.semantic_digest(data)),
  }
}

///|
/// 一条 id=0 且 id_str="" 的 elem（验证回退 Provider，不产生记录 id "0"）。
pub fn synth_no_id_elem() -> @bilidm.DanmakuElem {
  let e : @bilidm.DanmakuElem = Default::default()
  e.content = "无 id 弹幕"
  e.progress = 1000
  e.mode = 1
  e.fontsize = 25
  e.color = 16777215U
  e
}

///|
/// 构造 DmSegMobileReply 字节。
pub fn reply_bytes(elems : Array[@bilidm.DanmakuElem]) -> Bytes {
  let reply : @bilidm.DmSegMobileReply = Default::default()
  reply.elems = elems
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try {
    reply.write(buf)
    Ok(())
  } catch {
    _ => Err(Failure("write failed"))
  }
  match r {
    Ok(_) => buf.to_bytes()
    Err(_) => Bytes::from_array([])
  }
}
