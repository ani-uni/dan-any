// watermark 插件测试：清单、注入/校验/剥离往返、签名与资源校验、可见水印与零宽剥离、
// run_plugin 分发与错误路径、输入不可变。

///|
fn[T : @lib.Write] wm_to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(
    try {
      msg.write(buf)
      Ok(())
    } catch {
      e => Err(e)
    },
  )
  buf.to_bytes()
}

///|
fn wm_empty_batch() -> @v3.DanmakuBundle {
  {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    preservation: None,
    dedupe_report: None,
    origin_metas: [],
  }
}

///|
fn wm_batch(records : Array[@v3.DanmakuRecord]) -> @v3.DanmakuBundle {
  { ..wm_empty_batch(), records }
}

///|
fn wm_record(
  id : String,
  position_ms : UInt,
  body : @v3.DanmakuContent_Body,
) -> @v3.DanmakuRecord {
  let content : @v3.DanmakuContent = @v3.DanmakuContent::{ body: body }
  let data : @v3.Danmaku = {
    time: Some({ position_ms, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some(content),
    send_time: None,
  }
  {
    id,
    data: Some(data),
    content_digest: Some(@digest.semantic_digest(data)),
  }
}

///|
fn wm_text_record(
  id : String,
  position_ms : UInt,
  text : String,
) -> @v3.DanmakuRecord {
  wm_record(id, position_ms, @v3.DanmakuContent_Body::Text(text))
}

///|
fn wm_rich_record(
  id : String,
  position_ms : UInt,
  blocks : Array[@v3.RichTextBlock],
) -> @v3.DanmakuRecord {
  let rich : @v3.RichText = @v3.RichText::{ blocks: blocks }
  wm_record(
    id,
    position_ms,
    @v3.DanmakuContent_Body::RichText(rich),
  )
}

///|
fn wm_text_block(text : String) -> @v3.RichTextBlock {
  { block: @v3.RichTextBlock_Block::Text(text) }
}

///|
fn wm_text_of(r : @v3.DanmakuRecord) -> String {
  match r.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(text) => text
            _ => ""
          }
        None => ""
      }
    None => ""
  }
}

///|
fn wm_rich_texts(r : @v3.DanmakuRecord) -> Array[String] {
  let out : Array[String] = []
  match r.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::RichText(rich) =>
              for block in rich.blocks {
                match block.block {
                  @v3.RichTextBlock_Block::Text(text) => out.push(text)
                  _ => ()
                }
              }
            _ => ()
          }
        None => ()
      }
    None => ()
  }
  out
}

///|
fn wm_inject_config(
  text : String,
  secret : String,
) -> @v3.WatermarkInjectConfig {
  {
    text,
    secret,
    resource_key: "episode:42",
    interval_sec: 30U,
    first_sec: 5U,
    max_watermarks: 3U,
    timestamp_ms: Some(1700000000000UL),
    nonce: Some(0xABCDU),
    random_seed: Some(12345UL),
    derive_resource_from_origin: None,
    record_provenance: None,
  }
}

///|
fn wm_repeat_char(c : String, n : Int) -> String {
  let sb = StringBuilder()
  for _ in 0..<n {
    sb.write_string(c)
  }
  sb.to_string()
}

///|
fn wm_expected_digest(r : @v3.DanmakuRecord) -> @v3.Digest? {
  match r.data {
    Some(data) => Some(@digest.semantic_digest(data))
    None => None
  }
}

///|
test "plugin_manifest：声明 inject / verify / strip 精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(PLUGIN_ID, "dan_any.plugin.watermark")
  assert_eq(ALGORITHM_VERSION, "1")
  assert_eq(manifest.plugin_id, "dan_any.plugin.watermark")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 3)

  let inject = manifest.methods[0]
  assert_eq(inject.name, "inject")
  assert_eq(inject.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(inject.config_type, "dan_any.v3.WatermarkInjectConfig")
  assert_eq(inject.report_type, "dan_any.v3.WatermarkInjectReport")
  assert_eq(inject.returns_bundle, true)
  assert_eq(inject.resumable, false)

  let verify = manifest.methods[1]
  assert_eq(verify.name, "verify")
  assert_eq(verify.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(verify.config_type, "dan_any.v3.WatermarkVerifyConfig")
  assert_eq(verify.report_type, "dan_any.v3.WatermarkVerifyReport")
  assert_eq(verify.returns_bundle, true)
  assert_eq(verify.resumable, false)

  let strip = manifest.methods[2]
  assert_eq(strip.name, "strip")
  assert_eq(strip.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(strip.config_type, "")
  assert_eq(strip.report_type, "dan_any.v3.WatermarkStripReport")
  assert_eq(strip.returns_bundle, true)
  assert_eq(strip.resumable, false)
}

///|
test "inject + verify 往返：注入多条、重算摘要且不修改输入" {
  let batch = wm_batch([
    wm_text_record("r1", 1000U, "hello"),
    wm_text_record("r2", 8000U, "world"),
    wm_text_record("r3", 20000U, ""),
    wm_text_record("r4", 40000U, "third"),
    wm_text_record("r5", 60000U, "fourth"),
    wm_rich_record("r6", 70000U, [wm_text_block("rich")]),
    wm_record("r7", 80000U, @v3.DanmakuContent_Body::Native(Bytes::from_array([b'\x01', b'\x02']))),
  ])
  let before_texts = [
    wm_text_of(batch.records[0]),
    wm_text_of(batch.records[1]),
    wm_text_of(batch.records[2]),
    wm_text_of(batch.records[3]),
    wm_text_of(batch.records[4]),
  ]
  let before_digests = [
    batch.records[0].content_digest,
    batch.records[1].content_digest,
    batch.records[2].content_digest,
    batch.records[3].content_digest,
    batch.records[4].content_digest,
  ]
  let cfg = wm_inject_config("内部水印", "unit-test-secret-0123456789")
  let watermark_local = "内部水印"
  let outcome = inject_watermarks(batch, cfg)
  assert_eq(outcome.report.input_count, 7U)
  assert_true(outcome.report.injected_count >= 2U)
  assert_true(outcome.report.injected_count <= 3U)
  assert_true(outcome.report.has_signature)
  assert_eq(outcome.report.algorithm_id, "dan_any.plugin.watermark")
  assert_eq(outcome.report.algorithm_version, "1")

  // 输入批次与记录保持原样
  for i in 0..<before_texts.length() {
    assert_eq(wm_text_of(batch.records[i]), before_texts[i])
    assert_eq(batch.records[i].content_digest, before_digests[i])
  }

  // 被注入的文本含零宽载荷，可见文本为水印 + 原文；其余记录原样保留
  let mut changed = 0U
  for i in 0..<outcome.batch.records.length() {
    let r = outcome.batch.records[i]
    if i < 5 && wm_text_of(r) != before_texts[i] {
      changed += 1U
      let injected = wm_text_of(r)
      assert_true(injected != @wm.strip_zero_width(injected))
      let visible = @wm.strip_zero_width(injected)
      let watermark = "内部水印"
      let original = before_texts[i]
      assert_true(
        visible == "\{watermark} \{original}" ||
        visible == "\{original} \{watermark}",
      )
      assert_eq(r.content_digest, wm_expected_digest(r))
      assert_true(r.content_digest != before_digests[i])
    } else if i >= 5 {
      assert_eq(wm_text_of(r), "")
      assert_eq(r.data, batch.records[i].data)
      assert_eq(r.content_digest, batch.records[i].content_digest)
    } else {
      assert_eq(r.data, batch.records[i].data)
      assert_eq(r.content_digest, batch.records[i].content_digest)
    }
  }
  assert_eq(changed, outcome.report.injected_count)

  let verify_cfg : @v3.WatermarkVerifyConfig = {
    secret: "unit-test-secret-0123456789",
    expected_resource_key: Some("episode:42"),
    attach_verified_provenance: None,
  }
  let report = verify_watermarks(outcome.batch, verify_cfg)
  assert_eq(report.scanned_count, 5U)
  assert_eq(report.valid_count, outcome.report.injected_count)
  assert_eq(report.invalid_signature_count, 0U)
  assert_eq(report.algorithm_id, "dan_any.plugin.watermark")
  assert_eq(report.algorithm_version, "1")
  assert_eq(report.matches.length().reinterpret_as_uint(), outcome.report.injected_count)
  let expected_minutes = (1700000000000L / 60000L).to_uint()
  for m in report.matches {
    assert_eq(m.record_id.length(), 2)
    assert_eq(m.deployment_tag.length(), 4)
    assert_eq(m.resource_hash.length(), 8)
    assert_eq(m.resource_matched, Some(true))
    assert_eq(m.timestamp_minutes, expected_minutes)
  }

  // 剥离零宽载荷后仅剩可见水印与原文
  let stripped = strip_watermarks(outcome.batch)
  assert_eq(stripped.report.input_count, 7U)
  assert_eq(stripped.report.stripped_count, outcome.report.injected_count)
  for i in 0..<5 {
    let injected_text = wm_text_of(outcome.batch.records[i])
    let visible = @wm.strip_zero_width(injected_text)
    assert_eq(wm_text_of(stripped.batch.records[i]), visible)
    if injected_text != before_texts[i] {
      assert_true(
        visible == "\{watermark_local} \{before_texts[i]}" ||
        visible == "\{before_texts[i]} \{watermark_local}",
      )
    } else {
      assert_eq(visible, before_texts[i])
    }
    assert_eq(
      stripped.batch.records[i].content_digest,
      wm_expected_digest(stripped.batch.records[i]),
    )
  }
  assert_eq(wm_text_of(stripped.batch.records[5]), "")
  assert_eq(wm_text_of(outcome.batch.records[5]), "")
}

///|
test "inject：净化后少于 2 码点无操作，返回原批次与 0 注入" {
  let batch = wm_batch([wm_text_record("r1", 1000U, "hello")])
  let cfg = wm_inject_config("a", "secret")
  let outcome = inject_watermarks(batch, cfg)
  assert_eq(outcome.report.input_count, 1U)
  assert_eq(outcome.report.injected_count, 0U)
  assert_eq(outcome.report.has_signature, false)
  assert_eq(outcome.batch, batch)
  assert_eq(wm_text_of(outcome.batch.records[0]), "hello")

  let invisible_cfg = wm_inject_config(" \u{200B} ", "secret")
  let invisible = inject_watermarks(batch, invisible_cfg)
  assert_eq(invisible.report.injected_count, 0U)
  assert_eq(invisible.batch, batch)
}

///|
test "inject：水印文本截断到 60 码点，空 secret 仅可见水印" {
  let original = "original"
  let long_text = wm_repeat_char("水", 70)
  let expected = wm_repeat_char("水", 60)
  let batch = wm_batch([wm_text_record("r1", 0U, original)])
  let cfg = wm_inject_config(long_text, "")
  let outcome = inject_watermarks(batch, cfg)
  assert_eq(outcome.report.injected_count, 1U)
  assert_eq(outcome.report.has_signature, false)
  let injected = wm_text_of(outcome.batch.records[0])
  assert_true(injected != original)
  let visible = @wm.strip_zero_width(injected)
  assert_true(
    visible == "\{expected} \{original}" ||
    visible == "\{original} \{expected}",
  )
  assert_true(!visible.contains(wm_repeat_char("水", 61)))
  // 空 secret 的可见水印没有可校验签名，也不会被当作 invalid-signature
  let verify_empty = verify_watermarks(
    outcome.batch,
    { secret: "", expected_resource_key: None, attach_verified_provenance: None },
  )
  assert_eq(verify_empty.scanned_count, 1U)
  assert_eq(verify_empty.valid_count, 0U)
  assert_eq(verify_empty.invalid_signature_count, 0U)
  let verify_wrong = verify_watermarks(
    outcome.batch,
    { secret: "other-secret", expected_resource_key: None, attach_verified_provenance: None },
  )
  assert_eq(verify_wrong.valid_count, 0U)
  assert_eq(verify_wrong.invalid_signature_count, 0U)
  let stripped = strip_watermarks(outcome.batch)
  assert_eq(stripped.report.stripped_count, 1U)
  assert_eq(wm_text_of(stripped.batch.records[0]), visible)
  assert_true(!wm_text_of(stripped.batch.records[0]).contains("\u{200B}"))
}

///|
test "verify：错误 secret 记为 invalid-signature" {
  let batch = wm_batch([wm_text_record("r1", 0U, "hello")])
  let cfg = wm_inject_config("内部水印", "correct-secret-123")
  let injected = inject_watermarks(batch, cfg)
  assert_eq(injected.report.injected_count, 1U)
  assert_true(injected.report.has_signature)
  let report = verify_watermarks(
    injected.batch,
    { secret: "wrong-secret-456", expected_resource_key: None, attach_verified_provenance: None },
  )
  assert_eq(report.scanned_count, 1U)
  assert_eq(report.valid_count, 0U)
  assert_eq(report.invalid_signature_count, 1U)
  assert_eq(report.matches.length(), 0)
}

///|
test "verify：资源键匹配与不匹配" {
  let batch = wm_batch([wm_text_record("r1", 0U, "hello")])
  let cfg = wm_inject_config("内部水印", "secret-for-resource")
  let injected = inject_watermarks(batch, cfg)
  let matched = verify_watermarks(
    injected.batch,
    { secret: "secret-for-resource", expected_resource_key: Some("episode:42"), attach_verified_provenance: None },
  )
  assert_eq(matched.valid_count, 1U)
  assert_eq(matched.matches[0].resource_matched, Some(true))

  let mismatched = verify_watermarks(
    injected.batch,
    { secret: "secret-for-resource", expected_resource_key: Some("episode:99"), attach_verified_provenance: None },
  )
  assert_eq(mismatched.valid_count, 1U)
  assert_eq(mismatched.matches[0].resource_matched, Some(false))

  let unspecified = verify_watermarks(
    injected.batch,
    { secret: "secret-for-resource", expected_resource_key: None, attach_verified_provenance: None },
  )
  assert_eq(unspecified.valid_count, 1U)
  assert_eq(unspecified.matches[0].resource_matched, None)
}

///|
test "strip：剥离 Text 与 RichText 零宽字符、保留 Native 且重算摘要" {
  let native = Bytes::from_array([b'\xe4', b'\xb8', b'\xad'])
  let batch = wm_batch([
    wm_text_record("r1", 100U, "a\u{200B}b\u{200C}c"),
    wm_rich_record("r2", 200U, [
      wm_text_block("x\u{200D}y"),
      wm_text_block("plain"),
      { block: @v3.RichTextBlock_Block::NotSet },
    ]),
    wm_text_record("r3", 300U, "clean"),
    wm_record("r4", 400U, @v3.DanmakuContent_Body::Native(native)),
    wm_rich_record("r5", 500U, [wm_text_block("nochange")]),
  ])
  let original_text = wm_text_of(batch.records[0])
  let original_rich = wm_rich_texts(batch.records[1])
  let original_digests = [
    batch.records[0].content_digest,
    batch.records[1].content_digest,
    batch.records[2].content_digest,
    batch.records[3].content_digest,
    batch.records[4].content_digest,
  ]
  let outcome = strip_watermarks(batch)
  assert_eq(outcome.report.input_count, 5U)
  assert_eq(outcome.report.stripped_count, 2U)
  assert_eq(outcome.report.algorithm_id, "dan_any.plugin.watermark")
  assert_eq(outcome.report.algorithm_version, "1")

  // 输入不可变
  assert_eq(wm_text_of(batch.records[0]), original_text)
  assert_eq(wm_rich_texts(batch.records[1]), original_rich)

  assert_eq(wm_text_of(outcome.batch.records[0]), "abc")
  assert_eq(wm_rich_texts(outcome.batch.records[1]), ["xy", "plain"])
  assert_eq(wm_text_of(outcome.batch.records[2]), "clean")
  assert_eq(wm_rich_texts(outcome.batch.records[4]), ["nochange"])

  // 变更记录重算摘要；未变更记录保持原对象摘要
  assert_eq(
    outcome.batch.records[0].content_digest,
    wm_expected_digest(outcome.batch.records[0]),
  )
  assert_true(outcome.batch.records[0].content_digest != original_digests[0])
  assert_eq(
    outcome.batch.records[1].content_digest,
    wm_expected_digest(outcome.batch.records[1]),
  )
  assert_true(outcome.batch.records[1].content_digest != original_digests[1])
  assert_eq(outcome.batch.records[2].content_digest, original_digests[2])
  assert_eq(outcome.batch.records[3].content_digest, original_digests[3])
  assert_eq(outcome.batch.records[4].content_digest, original_digests[4])
  assert_eq(outcome.batch.records[3].data, batch.records[3].data)

  // 无零宽字符时不改变批次
  let clean_batch = wm_batch([wm_text_record("r1", 0U, "clean")])
  let clean_outcome = strip_watermarks(clean_batch)
  assert_eq(clean_outcome.report.stripped_count, 0U)
  assert_eq(clean_outcome.batch, clean_batch)
}

///|
test "run_plugin：错误 plugin_id、未知 method 与坏输入/坏配置" {
  let wrong_plugin : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "wrong-plugin",
    method_: "inject",
  }
  assert_eq(
    run_plugin(wrong_plugin).status,
    @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
  )

  let wrong_method : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "nope",
  }
  assert_eq(
    run_plugin(wrong_method).status,
    @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
  )

  let bad_batch : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "inject",
    payload: Bytes::from_array([b'\x0a', b'\xff']),
  }
  let bad_batch_resp = run_plugin(bad_batch)
  assert_eq(bad_batch_resp.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)
  assert_eq(bad_batch_resp.error, "batch decode failed")

  let batch = wm_batch([wm_text_record("r1", 0U, "hello")])
  let bad_config : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "inject",
    payload: wm_to_bytes(batch),
    config: Bytes::from_array([b'\x0a', b'\xff']),
  }
  let bad_config_resp = run_plugin(bad_config)
  assert_eq(
    bad_config_resp.status,
    @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
  )
  assert_eq(bad_config_resp.error, "config decode failed")

  let bad_verify_config : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "verify",
    payload: wm_to_bytes(batch),
    config: Bytes::from_array([b'\x0a', b'\xff']),
  }
  let bad_verify_resp = run_plugin(bad_verify_config)
  assert_eq(
    bad_verify_resp.status,
    @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
  )
  assert_eq(bad_verify_resp.error, "config decode failed")
}

///|
test "run_plugin：inject / verify / strip 端到端往返" {
  let batch = wm_batch([
    wm_text_record("r1", 1000U, "hello"),
    wm_text_record("r2", 8000U, "world"),
  ])
  let cfg = wm_inject_config("内部水印", "roundtrip-secret-987")
  let inject_req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "inject",
    payload: wm_to_bytes(batch),
    config: wm_to_bytes(cfg),
  }
  let inject_resp = run_plugin(inject_req)
  assert_eq(inject_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  assert_true(inject_resp.output_bundle.length() > 0)
  assert_true(inject_resp.report.length() > 0)
  let out_batch = @v3.DanmakuBundle::read(
    @lib.BytesReader::from_bytes(inject_resp.output_bundle),
  )
  let inject_report = @v3.WatermarkInjectReport::read(
    @lib.BytesReader::from_bytes(inject_resp.report),
  )
  assert_eq(inject_report.input_count, 2U)
  assert_true(inject_report.injected_count >= 1U)
  assert_true(inject_report.has_signature)
  assert_eq(wm_text_of(out_batch.records[0]), "hello")
  assert_true(wm_text_of(out_batch.records[1]) != "world")

  // verify 不产出 bundle
  let verify_cfg : @v3.WatermarkVerifyConfig = {
    secret: "roundtrip-secret-987",
    expected_resource_key: Some("episode:42"),
    attach_verified_provenance: None,
  }
  let verify_req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "verify",
    payload: inject_resp.output_bundle,
    config: wm_to_bytes(verify_cfg),
  }
  let verify_resp = run_plugin(verify_req)
  assert_eq(verify_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  assert_eq(verify_resp.output_bundle.length(), 0)
  let verify_report = @v3.WatermarkVerifyReport::read(
    @lib.BytesReader::from_bytes(verify_resp.report),
  )
  assert_eq(verify_report.valid_count, inject_report.injected_count)
  assert_eq(verify_report.scanned_count, 2U)

  // strip 产出恢复原文的 bundle
  let strip_req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "strip",
    payload: inject_resp.output_bundle,
  }
  let strip_resp = run_plugin(strip_req)
  assert_eq(strip_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let stripped_batch = @v3.DanmakuBundle::read(
    @lib.BytesReader::from_bytes(strip_resp.output_bundle),
  )
  let strip_report = @v3.WatermarkStripReport::read(
    @lib.BytesReader::from_bytes(strip_resp.report),
  )
  assert_eq(strip_report.input_count, 2U)
  assert_eq(strip_report.stripped_count, inject_report.injected_count)
  assert_eq(
    wm_text_of(stripped_batch.records[0]),
    @wm.strip_zero_width(wm_text_of(out_batch.records[0])),
  )
  assert_eq(
    wm_text_of(stripped_batch.records[1]),
    @wm.strip_zero_width(wm_text_of(out_batch.records[1])),
  )
  assert_true(!wm_text_of(stripped_batch.records[0]).contains("\u{200B}"))
  assert_true(!wm_text_of(stripped_batch.records[1]).contains("\u{200B}"))
}

///|
test "run_plugin：空 config 的 inject 使用默认配置并保持空文本无操作" {
  let batch = wm_batch([wm_text_record("r1", 0U, "hello")])
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "inject",
    payload: wm_to_bytes(batch),
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let report = @v3.WatermarkInjectReport::read(
    @lib.BytesReader::from_bytes(resp.report),
  )
  assert_eq(report.input_count, 1U)
  assert_eq(report.injected_count, 0U)
  assert_eq(report.has_signature, false)
  let out_batch = @v3.DanmakuBundle::read(
    @lib.BytesReader::from_bytes(resp.output_bundle),
  )
  assert_eq(wm_text_of(out_batch.records[0]), "hello")
}

///|
fn wm_upstream_batch() -> @v3.DanmakuBundle {
  let meta : @v3.OriginMeta = {
    platform: "bili",
    format: "bilibili.v1",
    source_media: Some({ platform: "bili", media_id: "av12345" }),
    adapter_id: "bili-adapter",
    adapter_version: "1",
    default_fidelity: None,
    extensions: [],
  }
  let origin : @v3.OriginRecord = {
    id: "o-bili-1",
    meta_index: 0U,
    source_danmaku: Some({ domain: "bili", id: "dm-001" }),
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: [],
    platform_id: "dm-001",
  }
  let link : @v3.OriginLink = {
    record_id: "r1",
    origins: [{ origin_id: "o-bili-1", locator: None, raw: None }],
  }
  {
    ..wm_batch([wm_text_record("r1", 1000U, "hello")]),
    origin_metas: [meta],
    origins: [origin],
    origin_links: [link],
  }
}

///|
fn wm_trace_ext_of(batch : @v3.DanmakuBundle, record_id : String) -> @v3.ExtensionPayload? {
  let by_id : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins {
    by_id[o.id] = o
  }
  for link in batch.origin_links {
    if link.record_id != record_id {
      continue
    }
    for att in link.origins {
      match by_id.get(att.origin_id) {
        Some(o) =>
          for ext in o.extensions {
            if ext.payload_type == WATERMARK_EXT_TRACE {
              return Some(ext)
            }
          }
        None => ()
      }
    }
  }
  None
}

///|
fn wm_verified_ext_count(batch : @v3.DanmakuBundle, record_id : String) -> Int {
  let by_id : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins {
    by_id[o.id] = o
  }
  let mut count = 0
  for link in batch.origin_links {
    if link.record_id != record_id {
      continue
    }
    for att in link.origins {
      match by_id.get(att.origin_id) {
        Some(o) =>
          for ext in o.extensions {
            if ext.payload_type == WATERMARK_EXT_VERIFIED {
              count += 1
            }
          }
        None => ()
      }
    }
  }
  count
}

///|
test "Provenance：上游 Origin 自动派生 resource_key，注入后 verify 自动匹配并采集来源" {
  let batch = wm_upstream_batch()
  let cfg : @v3.WatermarkInjectConfig = {
    ..wm_inject_config("内部水印", "secret-derive-123"),
    resource_key: "",
  }
  let outcome = inject_watermarks(batch, cfg)
  assert_eq(outcome.report.injected_count, 1U)
  assert_eq(outcome.report.provenance_origins_added, 1U)
  assert_true(outcome.batch.origin_metas.length() > 1)
  assert_true(outcome.batch.origins.length() > 1)
  assert_eq(outcome.batch.preservation is Some(_), true)
  match outcome.batch.preservation {
    Some(p) => assert_true(p.field_losses.contains({ field_path: "content.text", reason: "watermark_injected" }))
    None => ()
  }

  // 输入未被修改
  assert_eq(batch.origin_metas.length(), 1)
  assert_eq(batch.origins.length(), 1)
  assert_eq(batch.origin_links.length(), 1)
  assert_eq(batch.preservation, None)

  // 上游来源保留在 OriginLink 中
  let link = outcome.batch.origin_links[0]
  assert_eq(link.origins.length(), 2)
  assert_eq(link.origins[0].origin_id, "o-bili-1")

  let report = verify_watermarks(outcome.batch, {
    secret: "secret-derive-123",
    expected_resource_key: None,
    attach_verified_provenance: None,
  })
  assert_eq(report.valid_count, 1U)
  let m = report.matches[0]
  assert_eq(m.resource_matched, Some(true))
  assert_eq(m.origin_ids, ["o-bili-1"])
  assert_eq(m.source_platforms, ["bili"])
  assert_eq(m.source_media_ids, ["av12345"])
  assert_eq(m.source_danmaku_ids, ["dm-001"])
}

///|
test "Provenance 一致性：完整 bundle 一致，篡改 trace 扩展不一致" {
  let batch = wm_upstream_batch()
  let cfg : @v3.WatermarkInjectConfig = {
    ..wm_inject_config("内部水印", "secret-consistency-456"),
    resource_key: "",
  }
  let outcome = inject_watermarks(batch, cfg)
  assert_eq(outcome.report.provenance_origins_added, 1U)

  let intact = verify_watermarks(outcome.batch, {
    secret: "secret-consistency-456",
    expected_resource_key: None,
    attach_verified_provenance: None,
  })
  assert_eq(intact.valid_count, 1U)
  assert_eq(intact.matches[0].has_watermark_provenance, true)
  assert_eq(intact.matches[0].provenance_consistent, Some(true))
  assert_eq(intact.provenance_matched_count, 1U)
  assert_eq(intact.provenance_mismatch_count, 0U)

  // 篡改 trace 扩展中的 resource_hash
  let trace = wm_trace_ext_of(outcome.batch, "r1")
  match trace {
    Some(_) => {
      let tampered_data = @utf8.encode("{\"deployment_tag\":\"0000\",\"resource_hash\":\"deadbeef\",\"resource_key\":\"bili:av12345\",\"timestamp_minutes\":0,\"source_platforms\":[],\"source_media_ids\":[],\"source_origin_ids\":[],\"original_digest_hex\":\"\"}")
      let tampered_origins : Array[@v3.OriginRecord] = []
      for o in outcome.batch.origins {
        let exts : Array[@v3.ExtensionPayload] = []
        for e in o.extensions {
          if e.payload_type == WATERMARK_EXT_TRACE {
            exts.push({ ..e, data: tampered_data })
          } else {
            exts.push(e)
          }
        }
        tampered_origins.push({ ..o, extensions: exts })
      }
      let tampered_batch : @v3.DanmakuBundle = {
        ..outcome.batch,
        origins: tampered_origins,
      }
      let tampered = verify_watermarks(tampered_batch, {
        secret: "secret-consistency-456",
        expected_resource_key: None,
        attach_verified_provenance: None,
      })
      assert_eq(tampered.valid_count, 1U)
      assert_eq(tampered.matches[0].has_watermark_provenance, true)
      assert_eq(tampered.matches[0].provenance_consistent, Some(false))
      assert_eq(tampered.provenance_matched_count, 0U)
      assert_eq(tampered.provenance_mismatch_count, 1U)
    }
    None => assert_true(false)
  }
}

///|
test "Provenance 回写：无上游来源的跨格式重导入，verify 回写 dan_any.watermark.verified" {
  let batch = wm_batch([wm_text_record("r1", 1000U, "hello")])
  let cfg = wm_inject_config("内部水印", "secret-cross-format-789")
  let outcome = inject_watermarks(batch, cfg)
  let report = verify_watermarks(outcome.batch, {
    secret: "secret-cross-format-789",
    expected_resource_key: None,
    attach_verified_provenance: None,
  })
  assert_eq(report.valid_count, 1U)
  assert_eq(report.matches[0].has_watermark_provenance, true)
  assert_eq(report.matches[0].provenance_consistent, Some(true))

  // 跨格式重导入：剥离全部 Provenance，仅保留文本水印
  let reimported : @v3.DanmakuBundle = {
    ..outcome.batch,
    origin_metas: [],
    origins: [],
    origin_links: [],
  }
  let (updated, verify_report) = verify_watermarks_with_bundle(reimported, {
    secret: "secret-cross-format-789",
    expected_resource_key: None,
    attach_verified_provenance: Some(true),
  })
  assert_eq(verify_report.valid_count, 1U)
  assert_eq(verify_report.matches[0].resource_matched, None)
  match updated {
    Some(b) => {
      assert_true(b.origin_metas.length() > 0)
      assert_eq(b.origin_metas[0].platform, WATERMARK_META_PLATFORM)
      assert_eq(wm_verified_ext_count(b, "r1"), 1)
    }
    None => assert_true(false)
  }

  // run_plugin verify 在 attach_verified_provenance 时输出 bundle
  let verify_cfg : @v3.WatermarkVerifyConfig = {
    secret: "secret-cross-format-789",
    expected_resource_key: None,
    attach_verified_provenance: Some(true),
  }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "verify",
    payload: wm_to_bytes(reimported),
    config: wm_to_bytes(verify_cfg),
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  assert_true(resp.output_bundle.length() > 0)
}

///|
test "Provenance 关闭：record_provenance = Some(false) 不添加 OriginRecord 与 PreservationReport" {
  let batch = wm_upstream_batch()
  let cfg : @v3.WatermarkInjectConfig = {
    ..wm_inject_config("内部水印", "secret-no-provenance-abc"),
    resource_key: "",
    record_provenance: Some(false),
  }
  let outcome = inject_watermarks(batch, cfg)
  assert_eq(outcome.report.injected_count, 1U)
  assert_eq(outcome.report.provenance_origins_added, 0U)
  assert_eq(outcome.batch.origin_metas.length(), 1)
  assert_eq(outcome.batch.origins.length(), 1)
  assert_eq(outcome.batch.origin_links.length(), 1)
  assert_eq(outcome.batch.preservation, None)
  assert_eq(outcome.batch.origin_links[0].origins.length(), 1)

  let report = verify_watermarks(outcome.batch, {
    secret: "secret-no-provenance-abc",
    expected_resource_key: None,
    attach_verified_provenance: None,
  })
  assert_eq(report.valid_count, 1U)
  assert_eq(report.matches[0].resource_matched, Some(true))
  assert_eq(report.matches[0].has_watermark_provenance, false)
  assert_eq(report.matches[0].provenance_consistent, None)
}
