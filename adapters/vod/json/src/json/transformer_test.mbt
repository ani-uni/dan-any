// VOD JSON Transformer（严格输出）与反向转换器测试（§22/§23/§27）。

///|
fn tdet() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn timport_text(text : String) -> @v3.DanmakuBundle raise {
  let a : &@adapter_api.DanmakuAdapter = @json.VodJsonAdapter::new()
  a.import_bytes(@utf8.encode(text), tdet())
}

///|
fn texport(batch : @v3.DanmakuBundle) -> String raise {
  let t : &@adapter_api.DanmakuTransformer = @json.VodJsonTransformer::new()
  @utf8.decode(t.export_bytes(batch))
}

///|
fn texport_policy(
  batch : @v3.DanmakuBundle,
  p : @adapter_api.ExportEmbedPolicy,
) -> String raise {
  let t : &@adapter_api.DanmakuTransformer = @json.VodJsonTransformer::with_options(
    p,
  )
  @utf8.decode(t.export_bytes(batch))
}

///|
let dmku_sample : String = "{\"code\":23,\"name\":\"show\",\"danum\":2,\"danmuku\":[[2,\"right\",\"#fff\",\"\",\"欢迎\",\"\",\"\",\"27.5px\",\"system\"],[6,\"top\",\"#fb7299\",\"\",\"礼仪\",\"\",\"\",\"27.5px\",\"system\"],[12.34,\"right\",\"rgb(0, 255, 170)\",\"cid-1\",\"滚动\",\"ip\",\"date\",\"27.5px\",\"游客\"],[23.45,\"top\",\"#FF0000\",\"cid-2\",\"顶部\",\"ip\",\"date\",\"25px\",\"管理员\"]]}"

///|
test "导出：code=23、6 位大写 hex、整数 px、9 段、两条系统提示恢复" {
  let batch = timport_text(dmku_sample)
  let out = texport(batch)
  assert_true(out.contains("\"code\":23"))
  assert_true(out.contains("\"danum\":2"))
  assert_true(out.contains("#00FFAA"))
  assert_true(out.contains("\"28px\""))
  assert_true(out.contains("\"25px\""))
  // 两条系统提示在导出时从 vod.skipped 恢复到开头
  assert_true(out.contains("\"\\u6b22\\u8fce\"") || out.contains("欢迎"))
  // 内嵌载体段未出现在原生来源导出（根级 dan_any 是产物标记，允许存在）
  assert_false(out.contains("\"lossy\""))
}

///|
test "导出：原生往返幂等（导出→重导入→再导出逐字节一致）" {
  let b1 = timport_text(dmku_sample)
  let out1 = texport(b1)
  let b2 = timport_text(out1)
  let out2 = texport(b2)
  assert_eq(out2, out1)
  assert_eq(b2.records.length(), 2)
}

///|
test "导出：空批次仍产出合法空载体" {
  let batch : @v3.DanmakuBundle = {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = texport(batch)
  assert_true(out.contains("\"code\":23"))
  assert_true(out.contains("\"danum\":0"))
  assert_true(out.contains("\"danmuku\":[]"))
}

///|
test "反向：无来源 Embed 内嵌段可无损还原" {
  let b1 = timport_text(
    "{\"code\":23,\"name\":\"x\",\"danum\":1,\"danmuku\":[[1,\"right\",\"#fff\",\"\",\"hello\",\"\",\"\",\"25px\",\"\"]]}",
  )
  // 抹掉来源，模拟跨格式转换
  let b2 : @v3.DanmakuBundle = {
    records: b1.records,
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = texport(b2)
  assert_true(out.contains("dan_any"))
  let back = timport_text(out)
  assert_eq(back.records.length(), 1)
  guard! back.records[0].data.unwrap().content.unwrap().body
    is @v3.DanmakuContent_Body::Text(t)
  assert_eq(t, "hello")
  let o_back = back.origins[0]
  assert_true(@dan_any.is_restored_origin(o_back))
  assert_true(o_back.source_danmaku is None)
  assert_true(o_back.source_author is None)
  assert_true(@json_ext.read_platform_id(o_back) is None)
  assert_eq(
    o_back.id,
    @identity.origin_id_v1(
      "vod",
      danmaku_id="restored:\{back.records[0].id}",
      author_id="anonymous",
    ),
  )
}

///|
test "反向：Lossy 有损标记重导入被拒绝" {
  let b1 = timport_text(
    "{\"code\":23,\"name\":\"x\",\"danum\":1,\"danmuku\":[[1,\"right\",\"#fff\",\"\",\"hello\",\"\",\"\",\"25px\",\"\"]]}",
  )
  let b2 : @v3.DanmakuBundle = {
    records: b1.records,
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = texport_policy(b2, @adapter_api.ExportEmbedPolicy::Lossy)
  assert_true(out.contains("lossy"))
  let reimport : Result[@v3.DanmakuBundle, Error] = Ok(timport_text(out)) catch {
    e => Err(e)
  }
  match reimport {
    Err(_) => ()
    Ok(_) => fail("Lossy 产物重导入必须被拒绝")
  }
}

///|
/// 审查 I2：time/color 语义缺失时不得伪造 0/#FFFFFF（应回放原始非法值）
test "审查I2：time/color None 导出回放原始值（不伪造 0/#FFFFFF）" {
  let text = "{\"code\":23,\"name\":\"x\",\"danum\":1,\"danmuku\":[[1,\"right\",\"#fff\",\"\",\"欢迎\",\"\",\"\",\"27.5px\",\"system\"],[\"bad-time\",\"right\",\"red\",\"cid-1\",\"hello\",\"ip\",\"date\",\"25px\",\"user\"]]}"
  let batch = timport_text(text)
  let d0 = batch.records[0].data.unwrap()
  assert_true(d0.time is None)
  assert_true(d0.appearance.unwrap().font.unwrap().color_argb is None)
  let out = texport(batch)
  // 原始非法值必须回放（重导入重新记 FieldLoss），不得变成 "0" / "#FFFFFF"
  assert_true(out.contains("bad-time"))
  assert_true(out.contains("\"red\""))
}

///|
/// 审查 I2：danum=0 全跳过时导出仍能恢复两条系统提示
test "审查I2：danum=0 往返保留系统提示（synthetic origin）" {
  let text = "{\"code\":23,\"name\":\"x\",\"danum\":0,\"danmuku\":[[2,\"right\",\"#fff\",\"\",\"欢迎\",\"\",\"\",\"27.5px\",\"system\"],[6,\"top\",\"#fb7299\",\"\",\"礼仪\",\"\",\"\",\"27.5px\",\"system\"]]}"
  let batch = timport_text(text)
  assert_eq(batch.records.length(), 0)
  let out = texport(batch)
  assert_true(out.contains("欢迎"))
  assert_true(out.contains("礼仪"))
  assert_true(out.contains("\"danum\":0"))
}
