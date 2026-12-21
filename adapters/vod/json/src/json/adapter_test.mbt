// VOD JSON（dmku / yzmplayer）适配器导入测试。
// 样本依据：HuaQiPro/seacms、xymov/xyplayer 的 dmku/init.php + class/danmu.class.php
// + yzmplayer.js；code 放宽（23/0/缺失）、颜色 rgb()、27.5px、9 段、两条系统提示。

///|
fn idp() -> @identity.DeterministicRecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1764400000000L)
}

///|
/// dmku 一手形态：两条系统提示 + 3 条真实弹幕，danum=3
fn sample_dmku() -> String {
  "{\"code\":23,\"name\":\"庆余年 第1集\",\"danum\":3,\"danmuku\":[[2,\"right\",\"#fff\",\"\",\"欢迎来到弹幕池\",\"1.1.1.1\",\"12-01 10:00\",\"27.5px\",\"system\"],[6,\"top\",\"#fb7299\",\"\",\"请遵守弹幕礼仪\",\"1.1.1.1\",\"12-01 10:00\",\"27.5px\",\"system\"],[12.34,\"right\",\"rgb(0, 255, 170)\",\"cid-1\",\"滚动弹幕\",\"1.2.3.4\",\"12-01 10:01\",\"27.5px\",\"游客\"],[23.45,\"top\",\"#FF0000\",\"cid-2\",\"顶部弹幕\",\"1.2.3.5\",\"12-01 10:02\",\"25px\",\"管理员\"],[34.56,\"bottom\",\"00FF00\",\"cid-3\",\"底部弹幕\",\"1.2.3.6\",\"12-01 10:03\",\"24px\",\"游客\"]]}"
}

///|
/// v2/danmu_api 形态：code=0、8 段、整数 px、紧凑颜色
fn sample_v2() -> String {
  "{\"code\":0,\"name\":\"fixture-video\",\"danum\":1,\"danmuku\":[[1.25,\"top\",\"#00FFAA\",\"\",\"hello\",\"\",\"\",\"25px\"]]}"
}

///|
/// 异常形态：danum=0（全跳过）、未知 mode、坏颜色、空文本、非数组元素
fn sample_bad() -> String {
  "{\"danum\":3,\"name\":\"bad\",\"danmuku\":[[1,\"right\",\"#fff\",\"ip\",\"sys1\"],[2,\"top\",\"#fb7299\",\"ip\",\"sys2\"],[3,\"unknown\",\"red\",\"cid-x\",\"未知模式\",\"ip\",\"date\",\"25px\",\"user\"],[4,\"right\",\"#fff\",\"cid-y\",\"\",\"ip\",\"date\",\"25px\",\"user\"],[5,\"right\",\"#123456\",\"cid-z\",\"合法\",\"ip\",\"date\",\"25px\",\"user\"]]}"
}

///|
test "dmku 原生导入：跳过两条系统提示、9 段原样、颜色/字号/模式/来源" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.VodJsonAdapter::new()
  let batch = adapter.import_bytes(@utf8.encode(sample_dmku()), idp())
  assert_eq(batch.records.length(), 3)
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 12340U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb.unwrap(), 0xFF00FFAAU)
  assert_eq(f0.size_px.unwrap(), 28U) // 27.5px 四舍五入
  // 行[3] 是 dmku 的 cid（不是发送者）→ source_danmaku；作者不伪造
  let o0 = batch.origins[0]
  assert_eq(o0.source_danmaku.unwrap().id, "cid-1")
  assert_true(o0.source_author is None)
  // 整行原样进 vod.raw（含 rgb() 原串与 9 段）
  let raw = @common.raw_of(o0.extensions)
  assert_true(raw.contains("rgb(0, 255, 170)"))
  assert_true(raw.contains("cid-1"))
  // 两条系统提示进 vod.skipped（导出可恢复）
  assert_eq(@common.skipped_of(batch.origins[0].extensions).length(), 2)
}

///|
test "v2/danmu_api 形态导入：code=0 放宽、8 段兼容" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.VodJsonAdapter::new()
  let batch = adapter.import_bytes(@utf8.encode(sample_v2()), idp())
  assert_eq(batch.records.length(), 1)
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 1250U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  let o0 = batch.origins[0]
  assert_true(o0.source_danmaku is None)
  let tracker = @identity.DigestOriginTracker::new()
  let fallback0 = tracker.next_fallback_danmaku_id(
    batch.records[0].content_digest.unwrap(),
  )
  assert_eq(
    o0.id,
    @identity.origin_id_v1("vod", danmaku_id=fallback0, author_id=""),
  )
}

///|
test "danum=0 特判：全进 skipped，不把系统提示当真弹幕" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.VodJsonAdapter::new()
  let text = "{\"code\":23,\"name\":\"x\",\"danum\":0,\"danmuku\":[[2,\"right\",\"#fff\",\"\",\"欢迎\",\"\",\"\",\"27.5px\",\"system\"],[6,\"top\",\"#fb7299\",\"\",\"礼仪\",\"\",\"\",\"27.5px\",\"system\"]]}"
  let batch = adapter.import_bytes(@utf8.encode(text), idp())
  assert_eq(batch.records.length(), 0)
}

///|
test "detect：dmku/v2 两种形态都命中；非vod对象不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.VodJsonAdapter::new()
  assert_true(adapter.detect(@utf8.encode(sample_dmku())))
  assert_true(adapter.detect(@utf8.encode(sample_v2())))
  assert_false(
    adapter.detect(
      @utf8.encode("{\"code\":0,\"data\":[[1,0,16777215,\"a\",\"x\"]]}"),
    ),
  )
}

// ---- 审查回归：I1 doc/skipped 挂载、I3 detect 碰撞 ----

///|
/// 审查 I1：首条真实行非法（空文本）时，doc/skipped 仍须挂到后续合法 origin
test "审查I1：首条真实行非法时 doc/skipped 不丢" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.VodJsonAdapter::new()
  let text = "{\"code\":23,\"name\":\"show\",\"danum\":3,\"danmuku\":[[2,\"right\",\"#fff\",\"\",\"欢迎\",\"\",\"\",\"27.5px\",\"system\"],[6,\"top\",\"#fb7299\",\"\",\"礼仪\",\"\",\"\",\"27.5px\",\"system\"],[3,\"right\",\"#fff\",\"cid-x\",\"\",\"ip\",\"date\",\"25px\",\"user\"],[4,\"right\",\"#123456\",\"cid-y\",\"合法\",\"ip\",\"date\",\"25px\",\"user\"],[5,\"right\",\"#654321\",\"cid-z\",\"也合法\",\"ip\",\"date\",\"25px\",\"user\"]]}"
  let batch = adapter.import_bytes(@utf8.encode(text), idp())
  assert_eq(batch.records.length(), 2)
  // 任一 origin 上能找到 doc 与 skipped 即可（不得因首条非法行而整体丢失）
  let mut has_doc = false
  let mut has_skipped = false
  for o in batch.origins {
    for e in o.extensions {
      if e.payload_type == @common.VOD_EXT_DOC {
        has_doc = true
      }
      if e.payload_type == @common.VOD_EXT_SKIPPED {
        has_skipped = true
      }
    }
  }
  assert_true(has_doc)
  assert_true(has_skipped)
  assert_eq(@common.skipped_of(batch.origins[0].extensions).length(), 2)
}

///|
/// 审查 I3：artplayer 同用 danmuku 键但无 danum → vod detect 必须拒绝
test "审查I3：detect 不误吞 artplayer（danmuku 对象数组，无 danum）" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.VodJsonAdapter::new()
  let artplayer = "{\"danmuku\":[{\"text\":\"hello\",\"time\":1.25,\"mode\":1,\"color\":\"#00FFAA\"}]}"
  assert_false(adapter.detect(@utf8.encode(artplayer)))
}

///|
/// 审查 I4：sample_bad 形态导入不崩、未知 mode/坏颜色/空文本都有 FieldLoss
test "审查I4：异常样本导入：未知 mode/坏颜色/空文本 FieldLoss" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.VodJsonAdapter::new()
  let batch = adapter.import_bytes(@utf8.encode(sample_bad()), idp())
  assert_eq(batch.records.length(), 2) // sys1/sys2 跳过、空文本跳过、未知mode/坏色+合法保留
  // records[0] 是 [2] 未知mode+"red" 坏色那条；[3] 空文本跳过、[4] 合法
  let r0 = batch.records[0]
  guard! r0.data.unwrap().content.unwrap().body
    is @v3.DanmakuContent_Body::Text(t0)
  assert_true(t0.contains("未知")) // 确认取的是坏色那条
  let f0 = r0.data.unwrap().appearance.unwrap().font.unwrap()
  assert_true(f0.color_argb is None) // "red" 非法 → 颜色置空
  assert_eq(
    r0.data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_SCROLL_RTL,
  ) // 未知mode回退滚动
  let losses = batch.preservation.unwrap().field_losses
  assert_true(losses.iter().any(l => l.field_path == "[2][1]"))
  assert_true(losses.iter().any(l => l.field_path == "[2][2]"))
  assert_true(losses.iter().any(l => l.field_path == "[3][4]"))
}

///|
test "统一契约：原生/恢复/Lossy/Pure/来源顺序无关/无 ID 往返" {
  let adapter : &@adapter_api.DanmakuAdapter =
    @json.VodJsonAdapter::with_media_id("vod-media")
  let transformer : &@adapter_api.DanmakuTransformer =
    @json.VodJsonTransformer::new()
  let bytes = @utf8.encode(sample_dmku())
  let idp = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let bundle = adapter.import_bytes(bytes, idp)
  @contract.assert_bundle_contract(bundle)
  @contract.assert_native_roundtrip(adapter, transformer, bytes)
  @contract.assert_restored_roundtrip(
    adapter,
    transformer,
    @contract.sample_foreign_bundle(),
  )
  let lossy : &@adapter_api.DanmakuTransformer =
    @json.VodJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Lossy,
    )
  let pure : &@adapter_api.DanmakuTransformer =
    @json.VodJsonTransformer::with_options(
      @adapter_api.ExportEmbedPolicy::Pure,
    )
  @contract.assert_lossy_and_pure(
    adapter,
    lossy,
    pure,
    @contract.sample_foreign_bundle(),
  )
  @contract.assert_no_id_roundtrip_stable(
    adapter,
    transformer,
    @utf8.encode(sample_v2()),
  )
  let record = bundle.records[0]
  let native_origin = bundle.origins[0]
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform=@common.VOD_PLATFORM,
    format="vod.json",
    adapter_id=@json.VOD_JSON_ID,
    adapter_version="0.1.0",
    restored=record,
    media_id="vod-media",
  )
  let foreign_sample = @contract.sample_foreign_bundle()
  let foreign_origin : @v3.OriginRecord = { ..foreign_sample.origins[0], meta_index: 1U }
  @contract.assert_origin_order_invariant(
    transformer,
    record,
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas=[bundle.origin_metas[0], foreign_sample.origin_metas[0]],
  )
}
