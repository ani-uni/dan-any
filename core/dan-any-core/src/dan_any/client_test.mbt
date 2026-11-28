// dan_any 包测试：产物客户端信息（结构化）与内嵌载体编解码。

///|
test "ClientInfo：for_transformer 填充当前实现标识，fields 顺序固定" {
  let i = @dan_any.ClientInfo::for_transformer(
    "dan_any.transformer.bili-xml",
    "0.1.0",
    "1176840",
  )
  assert_eq(i.client, "dan-any")
  assert_eq(i.impl_, "mbt")
  assert_eq(i.version, @dan_any.CLIENT_VERSION)
  assert_eq(i.transformer, "dan_any.transformer.bili-xml")
  assert_eq(i.transformer_version, "0.1.0")
  assert_eq(i.data, "1176840")
  let names : Array[String] = i.fields().map(p => p.0)
  assert_eq(names, ["client", "impl", "version", "transformer", "transformer_version", "data"])
}

///|
test "ClientInfo：JSON 往返无损（键名 impl 而非 MoonBit 字段名 impl_）" {
  let i = @dan_any.ClientInfo::for_transformer(
    "dan_any.transformer.baha-json",
    "0.1.0",
    "35412",
  )
  let text = i.to_json()
  assert_true(text.contains("\"impl\":\"mbt\""))
  assert_true(!text.contains("impl_"))
  let back = @dan_any.ClientInfo::from_json(text).unwrap()
  assert_eq(back, i)
}

///|
test "ClientInfo：描述串与 dan-any 产物判定" {
  let i = @dan_any.ClientInfo::for_transformer("dan_any.transformer.ddplay-json", "0.1.0", "1")
  assert_eq(
    i.describe(),
    "dan-any (mbt) 0.1.0 / transformer dan_any.transformer.ddplay-json 0.1.0",
  )
  assert_true(i.is_dan_any())
  // 缺 client 时回退看 transformer 前缀
  let legacy = @dan_any.ClientInfo::make("", "", "", "dan_any.transformer.bili-pb", "0.1.0", "")
  assert_true(legacy.is_dan_any())
  let foreign = @dan_any.ClientInfo::make("other", "rs", "1", "other.transformer", "1", "")
  assert_true(!foreign.is_dan_any())
}

///|
test "ClientInfo：非法/空 JSON 解析返回 None" {
  assert_true(@dan_any.ClientInfo::from_json("") is None)
  assert_true(@dan_any.ClientInfo::from_json("{") is None)
  assert_true(@dan_any.ClientInfo::from_json("[1,2]") is None)
}

///|
test "hex 编解码：大小写兼容，奇数长度与非 hex 字符拒绝" {
  let bytes = @utf8.encode("dan_any")
  let h = @dan_any.hex_encode(bytes)
  assert_eq(h, "64616e5f616e79")
  assert_eq(@dan_any.hex_decode(h), Some(bytes))
  assert_eq(@dan_any.hex_decode("64616E5F616E79"), Some(bytes))
  assert_true(@dan_any.hex_decode("abc") is None)
  assert_true(@dan_any.hex_decode("zz") is None)
}

///|
test "内嵌载体：encode/decode 往返，摘要校验通过" {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1234U, duration_ms: None }),
    author: Some({ id: Some({ domain: "baha", id: "abc" }) }),
    classification: Some({ tags: [@v3.TAG_ADVANCED] }),
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("你好") }),
    send_time: None,
  }
  let digest = @digest.semantic_digest(data)
  let record : @v3.DanmakuRecord = {
    id: "r1",
    data: Some(data),
    content_digest: Some(digest),
  }
  let encoded = @dan_any.encode_embedded(record)
  match @dan_any.decode_embedded(encoded) {
    @dan_any.DanAnyDecodeResult::Restored(r) => {
      assert_eq(r.id, "r1")
      assert_eq(r.content_digest, Some(digest))
    }
    _ => assert_true(false)
  }
  // bytes 版（PB 载体）同源同算法
  let raw = @dan_any.encode_embedded_bytes(record)
  match @dan_any.decode_embedded_bytes(raw) {
    @dan_any.DanAnyDecodeResult::Restored(r) => assert_eq(r.id, "r1")
    _ => assert_true(false)
  }
}

///|
test "内嵌载体：空串=Empty，lossy 哨兵=Lossy，损坏输入=Invalid" {
  match @dan_any.decode_embedded("") {
    @dan_any.DanAnyDecodeResult::Empty => ()
    _ => assert_true(false)
  }
  match @dan_any.decode_embedded("lossy") {
    @dan_any.DanAnyDecodeResult::Lossy => ()
    _ => assert_true(false)
  }
  match @dan_any.decode_embedded("zz") {
    @dan_any.DanAnyDecodeResult::Invalid(_) => ()
    _ => assert_true(false)
  }
}

///|
test "is_upgrade_lossy：升级标记 ∧ 语义有损才成立" {
  let ext : @v3.ExtensionPayload = {
    platform: "danuni",
    payload_type: @dan_any.UPGRADE_TIP_TYPE,
    version: 1U,
    data: @utf8.encode("{}"),
  }
  let lossy_origin : @v3.OriginRecord = {
    id: "o1",
    platform: "bili",
    format: "bili.xml",
    source_media: None,
    source_danmaku: None,
    source_author: None,
    adapter_id: "dan_any.adapter.bili-xml",
    adapter_version: "0.1.0",
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_PARTIAL,
      note: None,
    }),
    imported_at_ms: None,
    extensions: [ext],
  }
  assert_true(@dan_any.is_upgrade_lossy(lossy_origin))
  // 无升级标记 → 即使有损也不成立
  let native_origin : @v3.OriginRecord = {
    id: lossy_origin.id,
    platform: lossy_origin.platform,
    format: lossy_origin.format,
    source_media: None,
    source_danmaku: None,
    source_author: None,
    adapter_id: lossy_origin.adapter_id,
    adapter_version: lossy_origin.adapter_version,
    fidelity: lossy_origin.fidelity,
    imported_at_ms: None,
    extensions: [],
  }
  assert_true(!@dan_any.is_upgrade_lossy(native_origin))
}
