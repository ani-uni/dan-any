// processing 包测试共享夹具（blackbox test 包内所有 *_test.mbt 共享顶层定义）

///|
/// UTF-8 字符串 → Bytes
fn utf8(s : String) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  buf.write_string_utf8(s)
  buf.to_bytes()
}

///|
/// 构造语义体（默认 Placement=SCROLL_RTL）
fn mk_data(
  text : String,
  position : UInt32,
  author : String?,
  tags : Array[@v3.Tag],
) -> @v3.Danmaku {
  let author_obj : @v3.Author? = match author {
    Some(a) => {
      let parts = a.split("@").collect()
      let id = parts[0].to_string()
      let domain = if parts.length() > 1 {
        parts[1].to_string()
      } else {
        "dan_any"
      }
      Some({ id: Some({ domain, id, }), })
    }
    None => None
  }
  {
    time: Some({ position_ms: position, duration_ms: None, }),
    author: author_obj,
    classification: Some({ tags, }),
    appearance: Some({ placement: @v3.PLACEMENT_SCROLL_RTL, font: None, }),
    content: Some({ body: @v3.DanmakuContent_Body::Text(text), }),
    send_time: None,
  }
}

///|
/// 构造记录（digest 由语义体计算）
fn mk_record(
  id : String,
  text : String,
  position : UInt32,
  author : String?,
  tags : Array[@v3.Tag],
) -> @v3.DanmakuRecord raise {
  let data = mk_data(text, position, author, tags)
  { id, data: Some(data), content_digest: Some(@digest.semantic_digest(data)), }
}

///|
/// 构造无 digest 的记录（不应参与语义去重）
fn mk_record_no_digest(
  id : String,
  text : String,
  position : UInt32,
) -> @v3.DanmakuRecord {
  { id, data: Some(mk_data(text, position, None, [])), content_digest: None, }
}

///|
/// 构造来源
fn mk_origin(
  id : String,
  platform : String,
  adapter_id : String,
  semantic : @v3.Fidelity,
  extensions : Array[@v3.ExtensionPayload],
) -> @v3.OriginRecord {
  {
    id,
    platform,
    format: "test",
    source_media: Some({ platform, media_id: "m1", }),
    source_danmaku: Some({ domain: platform, id, }),
    source_author: None,
    adapter_id,
    adapter_version: "1",
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: semantic,
      note: None,
    }),
    imported_at_ms: None,
    extensions,
  }
}

///|
/// 构造来源关联
fn mk_link(
  record_id : String,
  origin_id : String,
  ordinal : UInt32,
) -> @v3.OriginLink {
  {
    record_id,
    origins: [
      {
        origin_id,
        locator: Some({ locator: @v3.RecordLocator_Locator::Ordinal(ordinal), }),
        raw: None,
      },
    ],
  }
}

///|
/// 构造权重信号
fn mk_signal(
  record_id : String,
  value : UInt32,
  algorithm_id : String,
  algorithm_version : String,
  computed_at_ms : UInt64?,
) -> @v3.WeightSignal {
  {
    target_record_id: record_id,
    value,
    algorithm_id,
    algorithm_version,
    computed_at_ms,
  }
}

///|
/// 构造扩展载荷
fn mk_ext(
  platform : String,
  payload_type : String,
  data : String,
) -> @v3.ExtensionPayload {
  { platform, payload_type, version: 1U, data: utf8(data), }
}
