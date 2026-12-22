// transform 测试：均匀采样、位置折叠、颜色重置/调色板/渐变循环。

///|
fn[T : @lib.Write] to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
fn empty_batch() -> @v3.DanmakuBundle {
  {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    header: None,
    origin_metas: [],
  }
}

///|
fn mk_record(
  id : String,
  pos : UInt,
  placement : @v3.Placement,
  color_argb : UInt?,
  gradient : @v3.TextGradient?,
) -> @v3.DanmakuRecord {
  let font : @v3.FontStyle? = match (color_argb, gradient) {
    (None, None) => None
    _ =>
      Some(@v3.FontStyle::{
        size_px: None,
        color_argb,
        opacity: None,
        bold: None,
        gradient,
      })
  }
  let data : @v3.Danmaku = {
    time: Some({ position_ms: pos, duration_ms: None }),
    author: None,
    classification: None,
    appearance: Some({ placement, font }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("t") }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: None }
}

///|
fn mk_no_time_record(id : String) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: None,
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("t") }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: None }
}

///|
fn mk_no_appearance_record(id : String, pos : UInt) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: pos, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("t") }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: None }
}

///|
fn placement_of(r : @v3.DanmakuRecord) -> @v3.Placement {
  match r.data {
    Some(d) =>
      match d.appearance {
        Some(a) => a.placement
        None => @v3.PLACEMENT_UNSPECIFIED
      }
    None => @v3.PLACEMENT_UNSPECIFIED
  }
}

///|
fn color_of(r : @v3.DanmakuRecord) -> UInt? {
  match r.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => f.color_argb
            None => None
          }
        None => None
      }
    None => None
  }
}

///|
fn gradient_of(r : @v3.DanmakuRecord) -> @v3.TextGradient? {
  match r.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => f.gradient
            None => None
          }
        None => None
      }
    None => None
  }
}

///|
fn sample_gradient() -> @v3.TextGradient {
  {
    stops: [
      @v3.ColorStop::{ color_argb: 0xFFFF0000U, position_permille: None },
      @v3.ColorStop::{ color_argb: 0xFF0000FFU, position_permille: None },
    ],
    angle_deg: None,
  }
}

///|
test "apply_transform：均匀采样按位置稳定排序并清理孤儿引用" {
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [
      mk_record("r0", 500U, @v3.PLACEMENT_SCROLL_RTL, None, None),
      mk_record("r1", 100U, @v3.PLACEMENT_SCROLL_RTL, None, None),
      mk_record("r2", 400U, @v3.PLACEMENT_SCROLL_RTL, None, None),
      mk_record("r3", 200U, @v3.PLACEMENT_SCROLL_RTL, None, None),
      mk_record("r4", 300U, @v3.PLACEMENT_SCROLL_RTL, None, None),
    ],
    origin_links: [
      { record_id: "r1", origins: [] },
      { record_id: "r0", origins: [] },
    ],
    weight_signals: [
      { target_record_id: "r3", value: 0.5, algorithm_id: "x", algorithm_version: "1", computed_at_ms: None },
      { target_record_id: "r0", value: 0.5, algorithm_id: "x", algorithm_version: "1", computed_at_ms: None },
    ],
    relations: [
      {
        source_id: "r1", target_id: "r3", kind: @v3.RELATION_DERIVED,
        algorithm_id: None, algorithm_version: None, confidence: None, created_at_ms: None,
      },
      {
        source_id: "r1", target_id: "r0", kind: @v3.RELATION_DERIVED,
        algorithm_id: None, algorithm_version: None, confidence: None, created_at_ms: None,
      },
    ],
    merge_groups: [
      {
        merged_record_id: "r1", member_ids: ["r1", "r0", "r3"], senders: [],
        member_count: 3U, duration_ms: 100U, algorithm_id: "x", algorithm_version: "1",
      },
      {
        merged_record_id: "r0", member_ids: ["r0"], senders: [],
        member_count: 1U, duration_ms: 0U, algorithm_id: "x", algorithm_version: "1",
      },
    ],
  }
  let config : @v3.TransformConfig = {
    ..Default::default(),
    max_records: Some(3U),
  }
  let out = apply_transform(batch, config)
  assert_eq(out.report.input_count, 5U)
  assert_eq(out.report.output_count, 3U)
  assert_eq(out.report.sampled_dropped, 2U)
  assert_eq(out.batch.records.length(), 3)
  assert_eq(out.batch.records[0].id, "r1")
  assert_eq(out.batch.records[1].id, "r3")
  assert_eq(out.batch.records[2].id, "r2")
  assert_eq(out.batch.origin_links.length(), 1)
  assert_eq(out.batch.origin_links[0].record_id, "r1")
  assert_eq(out.batch.weight_signals.length(), 1)
  assert_eq(out.batch.weight_signals[0].target_record_id, "r3")
  assert_eq(out.batch.relations.length(), 1)
  assert_eq(out.batch.relations[0].target_id, "r3")
  assert_eq(out.batch.merge_groups.length(), 1)
  assert_eq(out.batch.merge_groups[0].merged_record_id, "r1")
  assert_eq(out.batch.merge_groups[0].member_ids.length(), 2)
  assert_eq(out.batch.merge_groups[0].member_ids[0], "r1")
  assert_eq(out.batch.merge_groups[0].member_ids[1], "r3")
}

///|
test "apply_transform：缺失 time 视为 0 参与采样排序" {
  let batch = {
    ..empty_batch(),
    records: [
      mk_record("b", 100U, @v3.PLACEMENT_SCROLL_RTL, None, None),
      mk_no_time_record("a"),
    ],
  }
  let config : @v3.TransformConfig = {
    ..Default::default(),
    max_records: Some(1U),
  }
  let out = apply_transform(batch, config)
  assert_eq(out.batch.records.length(), 1)
  assert_eq(out.batch.records[0].id, "a")
  assert_eq(out.report.sampled_dropped, 1U)
}

///|
test "apply_transform：placement 折叠到滚动" {
  let recs = [
    mk_record("top", 100U, @v3.PLACEMENT_TOP, None, None),
    mk_record("bottom", 200U, @v3.PLACEMENT_BOTTOM, None, None),
    mk_record("ltr", 300U, @v3.PLACEMENT_SCROLL_LTR, None, None),
    mk_record("rtl", 400U, @v3.PLACEMENT_SCROLL_RTL, None, None),
  ]
  let c1 : @v3.TransformConfig = {
    ..Default::default(),
    fold_top_bottom_to_scroll: Some(true),
  }
  let out1 = apply_transform({ ..empty_batch(), records: recs }, c1)
  assert_eq(out1.report.placement_folded, 2U)
  assert_eq(out1.report.color_changed, 0U)
  assert_eq(placement_of(out1.batch.records[0]), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(placement_of(out1.batch.records[1]), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(placement_of(out1.batch.records[2]), @v3.PLACEMENT_SCROLL_LTR)
  assert_eq(placement_of(out1.batch.records[3]), @v3.PLACEMENT_SCROLL_RTL)
  assert_true(out1.batch.records[0].content_digest is Some(_))
  assert_true(out1.batch.records[3].content_digest is None)
  let c2 : @v3.TransformConfig = {
    ..Default::default(),
    fold_top_bottom_to_scroll: Some(true),
    fold_reverse_to_scroll: Some(true),
  }
  let out2 = apply_transform({ ..empty_batch(), records: recs }, c2)
  assert_eq(out2.report.placement_folded, 3U)
  for r in out2.batch.records {
    assert_eq(placement_of(r), @v3.PLACEMENT_SCROLL_RTL)
  }
}

///|
test "apply_transform：颜色重置、清除渐变与保留渐变" {
  let grad = sample_gradient()
  let recs = [
    mk_record("red", 100U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
    mk_record("grad", 200U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFF00FF00U), Some(grad)),
    mk_record("plain", 300U, @v3.PLACEMENT_SCROLL_RTL, None, None),
    mk_no_appearance_record("noapp", 400U),
  ]
  let config : @v3.TransformConfig = {
    ..Default::default(),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_RESET),
    reset_color_argb: Some(0xFFFFFFFFU),
  }
  let out = apply_transform({ ..empty_batch(), records: recs }, config)
  assert_eq(out.report.color_changed, 4U)
  for r in out.batch.records {
    assert_eq(color_of(r), Some(0xFFFFFFFFU))
    assert_true(gradient_of(r) is None)
    assert_true(r.content_digest is Some(_))
  }
  let keep : @v3.TransformConfig = {
    ..Default::default(),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_RESET),
    reset_color_argb: Some(0xFF112233U),
    preserve_gradient: Some(true),
  }
  let out2 = apply_transform(
    {
      ..empty_batch(),
      records: [
        mk_record("grad", 200U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFF00FF00U), Some(grad)),
        mk_record("red", 100U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
      ],
    },
    keep,
  )
  assert_eq(color_of(out2.batch.records[0]), Some(0xFF112233U))
  assert_eq(gradient_of(out2.batch.records[0]), Some(grad))
  assert_eq(color_of(out2.batch.records[1]), Some(0xFF112233U))
  assert_true(gradient_of(out2.batch.records[1]) is None)
  assert_eq(out2.report.color_changed, 2U)
}

///|
test "apply_transform：调色板只改白色、保留渐变并补全 alpha" {
  let grad = sample_gradient()
  let recs = [
    mk_record("w1", 100U, @v3.PLACEMENT_SCROLL_RTL, None, None),
    mk_record("w2", 200U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFFFFFFU), None),
    mk_record("red", 300U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
    mk_record("grad", 400U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFFFFFFU), Some(grad)),
  ]
  let config : @v3.TransformConfig = {
    ..Default::default(),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE),
    color_pool: [0x0000FF00U],
    random_seed: Some(42UL),
  }
  let out = apply_transform({ ..empty_batch(), records: recs }, config)
  assert_eq(out.report.color_changed, 2U)
  assert_eq(color_of(out.batch.records[0]), Some(0xFF00FF00U))
  assert_eq(color_of(out.batch.records[1]), Some(0xFF00FF00U))
  assert_eq(color_of(out.batch.records[2]), Some(0xFFFF0000U))
  assert_eq(color_of(out.batch.records[3]), Some(0xFFFFFFFFU))
  assert_eq(gradient_of(out.batch.records[3]), Some(grad))
  // only_recolor_white=false + preserve_gradient=false 时渐变记录也改色。
  let config2 : @v3.TransformConfig = {
    ..Default::default(),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE),
    color_pool: [0x123456U],
    only_recolor_white: Some(false),
    preserve_gradient: Some(false),
    random_seed: Some(7UL),
  }
  let out2 = apply_transform(
    {
      ..empty_batch(),
      records: [
        mk_record("red", 100U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
        mk_record("grad", 200U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFFFFFFU), Some(grad)),
      ],
    },
    config2,
  )
  assert_eq(out2.report.color_changed, 2U)
  assert_eq(color_of(out2.batch.records[0]), Some(0xFF123456U))
  assert_eq(color_of(out2.batch.records[1]), Some(0xFF123456U))
  assert_eq(gradient_of(out2.batch.records[1]), Some(grad))
}

///|
test "apply_transform：确定性 PRNG 与 0 种子回退" {
  let recs : Array[@v3.DanmakuRecord] = []
  for i in 0..<6 {
    recs.push(
      mk_record("r\{i}", (i * 100).reinterpret_as_uint(), @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
    )
  }
  let pool = [0xFF0000FFU, 0xFFFF00FFU, 0xFF00FFFFU]
  let config : @v3.TransformConfig = {
    ..Default::default(),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE),
    color_pool: pool,
    only_recolor_white: Some(false),
    random_seed: Some(12345UL),
  }
  let out1 = apply_transform({ ..empty_batch(), records: recs }, config)
  let out2 = apply_transform({ ..empty_batch(), records: recs }, config)
  for i in 0..<6 {
    let c1 = color_of(out1.batch.records[i])
    let c2 = color_of(out2.batch.records[i])
    assert_eq(c1, c2)
    match c1 {
      Some(c) => assert_true(pool.contains(c))
      None => fail("color expected")
    }
  }
  let zero : @v3.TransformConfig = { ..config, random_seed: Some(0UL) }
  let none : @v3.TransformConfig = { ..config, random_seed: None }
  let outz = apply_transform({ ..empty_batch(), records: recs }, zero)
  let outn = apply_transform({ ..empty_batch(), records: recs }, none)
  for i in 0..<6 {
    assert_eq(color_of(outz.batch.records[i]), color_of(outn.batch.records[i]))
  }
}

///|
test "apply_transform：cycle_gradient 线性插值与停靠点位置" {
  let grad : @v3.TextGradient = {
    stops: [
      @v3.ColorStop::{ color_argb: 0xFFFF0000U, position_permille: Some(0U) },
      @v3.ColorStop::{ color_argb: 0xFF0000FFU, position_permille: Some(1000U) },
    ],
    angle_deg: None,
  }
  let config : @v3.TransformConfig = {
    ..Default::default(),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE),
    cycle_gradient: Some(grad),
    gradient_chance: Some(1.0),
    gradient_cycle_ms: Some(1000U),
    only_recolor_white: Some(false),
    random_seed: Some(1UL),
  }
  let recs = [
    mk_record("p0", 0U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
    mk_record("p500", 500U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
    mk_record("p750", 750U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
    mk_record("p1000", 1000U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
  ]
  let out = apply_transform({ ..empty_batch(), records: recs }, config)
  assert_eq(out.report.color_changed, 4U)
  assert_eq(color_of(out.batch.records[0]), Some(0xFFFF0000U))
  assert_eq(color_of(out.batch.records[1]), Some(0xFF800080U))
  assert_eq(color_of(out.batch.records[2]), Some(0xFF4000BFU))
  assert_eq(color_of(out.batch.records[3]), Some(0xFFFF0000U))
  // 未设置 position_permille 时按索引均匀分布。
  let grad3 : @v3.TextGradient = {
    stops: [
      @v3.ColorStop::{ color_argb: 0xFFFF0000U, position_permille: None },
      @v3.ColorStop::{ color_argb: 0xFF00FF00U, position_permille: None },
      @v3.ColorStop::{ color_argb: 0xFF0000FFU, position_permille: None },
    ],
    angle_deg: None,
  }
  let config3 : @v3.TransformConfig = {
    ..config,
    cycle_gradient: Some(grad3),
  }
  let out3 = apply_transform(
    {
      ..empty_batch(),
      records: [
        mk_record("q", 250U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
      ],
    },
    config3,
  )
  assert_eq(color_of(out3.batch.records[0]), Some(0xFF808000U))
  // gradient_chance=0 时回落到 color_pool。
  let fallback : @v3.TransformConfig = {
    ..Default::default(),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE),
    cycle_gradient: Some(grad),
    gradient_chance: Some(0.0),
    color_pool: [0xFF00FF00U],
    only_recolor_white: Some(false),
    random_seed: Some(3UL),
  }
  let out4 = apply_transform(
    {
      ..empty_batch(),
      records: [
        mk_record("f", 500U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
      ],
    },
    fallback,
  )
  assert_eq(color_of(out4.batch.records[0]), Some(0xFF00FF00U))
}

///|
test "plugin_manifest：声明 apply 的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.transform")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 1)
  let spec = manifest.methods[0]
  assert_eq(spec.name, "apply")
  assert_eq(spec.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(spec.config_type, "dan_any.v3.TransformConfig")
  assert_eq(spec.report_type, "dan_any.v3.TransformReport")
  assert_eq(spec.returns_bundle, true)
  assert_eq(spec.resumable, false)
}

///|
test "run_plugin：错误 plugin_id / method 返回对应状态" {
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "wrong-plugin",
    method_: "apply",
    payload: empty_batch() |> to_bytes,
  }
  assert_eq(run_plugin(req).status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
  let bad_method : @v3.PluginRequest = {
    ..req,
    plugin_id: "dan_any.plugin.transform",
    method_: "nope",
  }
  assert_eq(run_plugin(bad_method).status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD)
}

///|
test "run_plugin / PluginResponse 往返：apply 产出 bundle 与 report" {
  let batch = {
    ..empty_batch(),
    records: [
      mk_record("a", 1000U, @v3.PLACEMENT_TOP, Some(0xFFFF0000U), None),
      mk_record("b", 2000U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFF00FF00U), None),
    ],
  }
  let config : @v3.TransformConfig = {
    ..Default::default(),
    max_records: Some(1U),
    fold_top_bottom_to_scroll: Some(true),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_RESET),
    reset_color_argb: Some(0xFFFFFFFFU),
  }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.transform",
    method_: "apply",
    payload: batch |> to_bytes,
    config: config |> to_bytes,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(resp.output_bundle))
  assert_eq(out.records.length(), 1)
  assert_eq(out.records[0].id, "a")
  assert_eq(placement_of(out.records[0]), @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(color_of(out.records[0]), Some(0xFFFFFFFFU))
  let report = @v3.TransformReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.input_count, 2U)
  assert_eq(report.output_count, 1U)
  assert_eq(report.sampled_dropped, 1U)
  assert_eq(report.placement_folded, 1U)
  assert_eq(report.color_changed, 1U)
  assert_eq(report.algorithm_version, "1")
  let req2 = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(req |> to_bytes))
  assert_eq(req2.plugin_id, req.plugin_id)
  assert_eq(req2.method_, req.method_)
  assert_eq(req2.payload, req.payload)
  assert_eq(req2.config, req.config)
}

///|
test "apply_transform：默认配置与 max_records 边界不误删、不改序、不篡改输入" {
  let r0 : @v3.DanmakuRecord = {
    id: "r0",
    data: Some({
      time: Some({ position_ms: 500U, duration_ms: Some(3000U) }),
      author: Some({ id: Some({ domain: "bili", id: "u0" }) }),
      classification: Some({ tags: [@v3.Tag::TAG_PROTECTED] }),
      appearance: Some({
        placement: @v3.PLACEMENT_TOP,
        font: Some({
          size_px: Some(28U),
          color_argb: Some(0xFF123456U),
          opacity: Some(90U),
          bold: Some(true),
          gradient: Some(sample_gradient()),
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text("keep") }),
      send_time: Some({ seconds: 100L, nanos: 0 }),
    }),
    content_digest: None,
  }
  let r_none : @v3.DanmakuRecord = { id: "r_none", data: None, content_digest: None }
  let r1 = mk_record("r1", 100U, @v3.PLACEMENT_BOTTOM, Some(0xFFFFFFFFU), None)
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [r0, r_none, r1],
    origin_links: [{ record_id: "r0", origins: [] }],
    weight_signals: [
      { target_record_id: "r1", value: 0.7, algorithm_id: "a", algorithm_version: "1", computed_at_ms: None },
    ],
  }
  let snapshot = batch |> to_bytes
  for max_opt in [None, Some(0U), Some(3U), Some(10U)] {
    let out = apply_transform(batch, { ..Default::default(), max_records: max_opt })
    assert_eq(out.batch.records.length(), 3)
    assert_eq(out.batch.records[0].id, "r0")
    assert_eq(out.batch.records[1].id, "r_none")
    assert_eq(out.batch.records[2].id, "r1")
    assert_eq(out.report.sampled_dropped, 0U)
    assert_eq(out.report.placement_folded, 0U)
    assert_eq(out.report.color_changed, 0U)
    assert_eq(out.batch |> to_bytes, snapshot)
  }
  let active : @v3.TransformConfig = {
    ..Default::default(),
    fold_top_bottom_to_scroll: Some(true),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_RESET),
    reset_color_argb: Some(0xFF00AA00U),
    preserve_gradient: Some(true),
  }
  let out2 = apply_transform(batch, active)
  assert_eq(batch |> to_bytes, snapshot)
  assert_eq(out2.batch.records.length(), 3)
  assert_eq(out2.batch.records[1].data, None)
  let d0 = out2.batch.records[0].data.unwrap()
  assert_eq(d0.time, r0.data.unwrap().time)
  assert_eq(d0.author, r0.data.unwrap().author)
  assert_eq(d0.classification, r0.data.unwrap().classification)
  assert_eq(d0.content, r0.data.unwrap().content)
  assert_eq(d0.send_time, r0.data.unwrap().send_time)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.size_px, Some(28U))
  assert_eq(f0.opacity, Some(90U))
  assert_eq(f0.bold, Some(true))
  assert_eq(f0.gradient, Some(sample_gradient()))
  assert_eq(f0.color_argb, Some(0xFF00AA00U))
}

///|
fn pos_of_rec(r : @v3.DanmakuRecord) -> UInt {
  match r.data {
    Some(d) =>
      match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
    None => 0U
  }
}

///|
test "apply_transform：跨多组 (total, target) 均匀采样保持单调时间序、计数守恒与引用一致" {
  for total in [4, 7, 13, 25] {
    let records : Array[@v3.DanmakuRecord] = []
    let links : Array[@v3.OriginLink] = []
    let signals : Array[@v3.WeightSignal] = []
    let index_by_id : Map[String, Int] = Map([])
    for i in 0..<total {
      let id = "rec_\{i}"
      let pos = (((total - i) / 2) * 100).reinterpret_as_uint()
      records.push(mk_record(id, pos, @v3.PLACEMENT_SCROLL_RTL, None, None))
      links.push({ record_id: id, origins: [] })
      signals.push({
        target_record_id: id, value: 0.5, algorithm_id: "x", algorithm_version: "1", computed_at_ms: None,
      })
      index_by_id[id] = i
    }
    let batch : @v3.DanmakuBundle = {
      ..empty_batch(),
      records,
      origin_links: links,
      weight_signals: signals,
    }
    for target in [1, 2, total / 2, total - 1] {
      let out = apply_transform(
        batch,
        { ..Default::default(), max_records: Some(target.reinterpret_as_uint()) },
      )
      assert_eq(out.report.input_count, total.reinterpret_as_uint())
      assert_eq(out.report.output_count, target.reinterpret_as_uint())
      assert_eq(out.report.sampled_dropped, (total - target).reinterpret_as_uint())
      assert_eq(out.batch.records.length(), target)
      let seen : Map[String, Bool] = Map([])
      for k in 0..<target {
        let cur = out.batch.records[k]
        assert_false(seen.contains(cur.id))
        seen[cur.id] = true
        if k > 0 {
          let prev = out.batch.records[k - 1]
          let p_prev = pos_of_rec(prev)
          let p_cur = pos_of_rec(cur)
          assert_true(p_prev <= p_cur)
          if p_prev == p_cur {
            assert_true(index_by_id[prev.id] < index_by_id[cur.id])
          }
        }
      }
      assert_eq(out.batch.origin_links.length(), target)
      for link in out.batch.origin_links {
        assert_true(seen.contains(link.record_id))
      }
      assert_eq(out.batch.weight_signals.length(), target)
      for sig in out.batch.weight_signals {
        assert_true(seen.contains(sig.target_record_id))
      }
    }
  }
}

///|
test "apply_transform：渐变边界（0 周期/单停靠点/重合停靠点/空池）与 run_plugin 非法输入" {
  let r = mk_record("a", 500U, @v3.PLACEMENT_SCROLL_RTL, None, None)
  let zero_cycle_grad : @v3.TextGradient = {
    stops: [
      { color_argb: 0xFFFF0000U, position_permille: Some(500U) },
      { color_argb: 0xFF0000FFU, position_permille: Some(500U) },
    ],
    angle_deg: None,
  }
  let out = apply_transform(
    { ..empty_batch(), records: [r] },
    {
      ..Default::default(),
      color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE),
      cycle_gradient: Some(zero_cycle_grad),
      gradient_chance: Some(1.0),
      gradient_cycle_ms: Some(0U),
      random_seed: Some(1UL),
    },
  )
  assert_eq(out.report.color_changed, 1U)
  assert_eq(color_of(out.batch.records[0]), Some(0xFFFF0000U))

  let empty_pool_out = apply_transform(
    { ..empty_batch(), records: [r] },
    {
      ..Default::default(),
      color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE),
      color_pool: [],
      gradient_chance: Some(0.0),
    },
  )
  assert_eq(empty_pool_out.report.color_changed, 0U)
  assert_eq(color_of(empty_pool_out.batch.records[0]), None)

  let bad_payload = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.transform",
    method_: "apply",
    payload: Bytes::from_array([0x0F]),
  })
  assert_eq(bad_payload.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)

  let bad_config = run_plugin({
    ..Default::default(),
    plugin_id: "dan_any.plugin.transform",
    method_: "apply",
    payload: empty_batch() |> to_bytes,
    config: Bytes::from_array([0x0F]),
  })
  assert_eq(bad_config.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)
}

///|
fn mk_text_record(id : String, pos : UInt, text : String) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: pos, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: None }
}

///|
fn text_of_record(r : @v3.DanmakuRecord) -> String? {
  match r.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(t) => Some(t)
            _ => None
          }
        None => None
      }
    None => None
  }
}

///|
fn mk_test_ext(payload_type : String, json : String) -> @v3.ExtensionPayload {
  { payload_type, data: @utf8.encode(json) }
}

///|
fn mk_test_origin(
  id : String,
  meta_index : UInt,
  exts : Array[@v3.ExtensionPayload],
) -> @v3.OriginRecord {
  {
    id,
    meta_index,
    source_danmaku: None,
    source_author: None,
    fidelity: None,
    imported_at_ms: None,
    extensions: exts,
    platform_id: "",
  }
}

///|
fn mk_test_meta(platform : String) -> @v3.OriginMeta {
  {
    platform,
    format: "",
    source_media: None,
    adapter_id: "",
    adapter_version: "",
    default_fidelity: None,
    extensions: [],
  }
}

///|
fn mk_test_link(record_id : String, origin_ids : Array[String]) -> @v3.OriginLink {
  let origins : Array[@v3.OriginAttachment] = []
  for origin_id in origin_ids {
    origins.push({ origin_id, locator: None, raw: None })
  }
  { record_id, origins }
}

///|
fn mk_signal(
  record_id : String,
  value : Double,
  algorithm_id : String,
) -> @v3.WeightSignal {
  {
    target_record_id: record_id,
    value,
    algorithm_id,
    algorithm_version: "1",
    computed_at_ms: None,
  }
}

///|
test "apply_transform：gradient_skin 预设展开、cycle_gradient 优先与未知皮肤回退" {
  let rec = mk_record(
    "p500",
    500U,
    @v3.PLACEMENT_SCROLL_RTL,
    Some(0xFFFF0000U),
    None,
  )
  let base_cfg : @v3.TransformConfig = {
    ..Default::default(),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE),
    gradient_chance: Some(1.0),
    gradient_cycle_ms: Some(1000U),
    only_recolor_white: Some(false),
    random_seed: Some(1UL),
  }
  let bili = apply_transform(
    { ..empty_batch(), records: [rec] },
    { ..base_cfg, gradient_skin: Some(" BiliBili ") },
  )
  assert_eq(bili.report.color_changed, 1U)
  assert_eq(color_of(bili.batch.records[0]), Some(0xFF9795CCU))
  let rainbow = apply_transform(
    { ..empty_batch(), records: [rec] },
    { ..base_cfg, gradient_skin: Some("rainbow") },
  )
  assert_eq(color_of(rainbow.batch.records[0]), Some(0xFF00FF00U))
  let sweet = apply_transform(
    {
      ..empty_batch(),
      records: [
        mk_record(
          "p250",
          250U,
          @v3.PLACEMENT_SCROLL_RTL,
          Some(0xFFFF0000U),
          None,
        ),
      ],
    },
    { ..base_cfg, gradient_skin: Some("sweet") },
  )
  assert_eq(color_of(sweet.batch.records[0]), Some(0xFFE867A8U))
  let explicit = apply_transform(
    { ..empty_batch(), records: [rec] },
    {
      ..base_cfg,
      cycle_gradient: Some(sample_gradient()),
      gradient_skin: Some("rainbow"),
    },
  )
  assert_eq(color_of(explicit.batch.records[0]), Some(0xFF800080U))
  let fallback = apply_transform(
    { ..empty_batch(), records: [rec] },
    {
      ..base_cfg,
      gradient_skin: Some("no-such-skin"),
      color_pool: [0xFF123456U],
    },
  )
  assert_eq(color_of(fallback.batch.records[0]), Some(0xFF123456U))
  let blank = apply_transform(
    { ..empty_batch(), records: [rec] },
    {
      ..base_cfg,
      gradient_skin: Some("   "),
      color_pool: [0xFF654321U],
    },
  )
  assert_eq(color_of(blank.batch.records[0]), Some(0xFF654321U))
}

///|
test "apply_transform：force_recolor_platforms 大小写不敏感放行非白记录" {
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [
      mk_record("bili", 100U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFF0000U), None),
      mk_record("youku", 200U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFF0000FFU), None),
      mk_record("plain", 300U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFF00FF00U), None),
      mk_record("white", 400U, @v3.PLACEMENT_SCROLL_RTL, Some(0xFFFFFFFFU), None),
    ],
    origins: [
      mk_test_origin("o_bili", 0U, []),
      mk_test_origin("o_youku", 1U, []),
    ],
    origin_metas: [mk_test_meta("BiliBili"), mk_test_meta("youku")],
    origin_links: [mk_test_link("bili", ["o_bili"]), mk_test_link("youku", ["o_youku"])],
  }
  let config : @v3.TransformConfig = {
    ..Default::default(),
    color_mode: Some(@v3.ColorTransformMode::COLOR_TRANSFORM_PALETTE),
    color_pool: [0x00112233U],
    force_recolor_platforms: ["bilibili"],
    random_seed: Some(7UL),
  }
  let out = apply_transform(batch, config)
  assert_eq(out.report.color_changed, 2U)
  assert_eq(color_of(out.batch.records[0]), Some(0xFF112233U))
  assert_eq(color_of(out.batch.records[1]), Some(0xFF0000FFU))
  assert_eq(color_of(out.batch.records[2]), Some(0xFF00FF00U))
  assert_eq(color_of(out.batch.records[3]), Some(0xFF112233U))
  let all = apply_transform(
    batch,
    {
      ..config,
      force_recolor_platforms: [],
      only_recolor_white: Some(false),
    },
  )
  assert_eq(all.report.color_changed, 4U)
}

///|
test "apply_transform：like_badge 默认阈值/图标/分隔符、min_display 与紧凑计数" {
  let lb : @v3.LikeBadgeConfig = { ..Default::default(), enabled: true }
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [
      mk_text_record("below", 100U, "a"),
      mk_text_record("min", 200U, "b"),
      mk_text_record("normal", 300U, "c"),
      mk_text_record("hot", 400U, "d"),
      mk_text_record("big", 500U, "e"),
    ],
    weight_signals: [
      mk_signal("below", 4.0, "dan_any.signal.like_count.raw"),
      mk_signal("min", 5.0, "dan_any.signal.like_count.raw"),
      mk_signal("normal", 999.0, "dan_any.signal.like_count.raw"),
      mk_signal("hot", 1000.0, "dan_any.signal.like_count.raw"),
      mk_signal("big", 12345.0, "dan_any.signal.like_count.raw"),
    ],
  }
  let out = apply_transform(batch, { ..Default::default(), like_badge: Some(lb) })
  assert_eq(out.report.like_badges_applied, 4U)
  assert_eq(text_of_record(out.batch.records[0]), Some("a"))
  assert_true(out.batch.records[0].content_digest is None)
  assert_eq(text_of_record(out.batch.records[1]), Some("b\u{200A}♡5"))
  assert_eq(text_of_record(out.batch.records[2]), Some("c\u{200A}♡999"))
  assert_eq(text_of_record(out.batch.records[3]), Some("d\u{200A}🔥1.0k"))
  assert_eq(text_of_record(out.batch.records[4]), Some("e\u{200A}🔥1.2w"))
  for i in 1..<5 {
    let r = out.batch.records[i]
    match r.data {
      Some(d) => assert_eq(r.content_digest, Some(@digest.semantic_digest(d)))
      None => fail("missing data")
    }
  }
  let disabled = apply_transform(
    batch,
    {
      ..Default::default(),
      like_badge: Some({ ..lb, enabled: false }),
    },
  )
  assert_eq(disabled.report.like_badges_applied, 0U)
  assert_eq(text_of_record(disabled.batch.records[4]), Some("e"))
}

///|
test "apply_transform：like_badge 平台阈值覆盖、自定义样式与 compact 开关" {
  let lb : @v3.LikeBadgeConfig = {
    enabled: true,
    min_display: 10U,
    hot_threshold: 100U,
    platform_hot_thresholds: [
      @v3.PlatformHotThreshold::{ platform: "BiLi", hot_threshold: 50U },
    ],
    normal_icon: "N",
    hot_icon: "H",
    separator: " ",
    compact_numbers: Some(false),
  }
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [
      mk_text_record("b49", 100U, "a"),
      mk_text_record("b50", 200U, "b"),
      mk_text_record("b_big", 300U, "c"),
      mk_text_record("y50", 400U, "d"),
      mk_text_record("y100", 500U, "e"),
      mk_text_record("small", 600U, "f"),
    ],
    origins: [mk_test_origin("o1", 0U, []), mk_test_origin("o2", 1U, [])],
    origin_metas: [mk_test_meta("BILI"), mk_test_meta("youku")],
    origin_links: [
      mk_test_link("b49", ["o1"]),
      mk_test_link("b50", ["o1"]),
      mk_test_link("b_big", ["o1"]),
      mk_test_link("y50", ["o2"]),
      mk_test_link("y100", ["o2"]),
      mk_test_link("small", ["o1"]),
    ],
    weight_signals: [
      mk_signal("b49", 49.0, "dan_any.signal.like_count.raw"),
      mk_signal("b50", 50.0, "dan_any.signal.like_count.raw"),
      mk_signal("b_big", 12345.0, "dan_any.signal.like_count.raw"),
      mk_signal("y50", 50.0, "dan_any.signal.like_count.raw"),
      mk_signal("y100", 100.0, "dan_any.signal.like_count.raw"),
      mk_signal("small", 9.0, "dan_any.signal.like_count.raw"),
    ],
  }
  let out = apply_transform(batch, { ..Default::default(), like_badge: Some(lb) })
  assert_eq(out.report.like_badges_applied, 5U)
  assert_eq(text_of_record(out.batch.records[0]), Some("a N49"))
  assert_eq(text_of_record(out.batch.records[1]), Some("b H50"))
  assert_eq(text_of_record(out.batch.records[2]), Some("c H12345"))
  assert_eq(text_of_record(out.batch.records[3]), Some("d N50"))
  assert_eq(text_of_record(out.batch.records[4]), Some("e H100"))
  assert_eq(text_of_record(out.batch.records[5]), Some("f"))
}

///|
test "apply_transform：like_badge 点赞数优先级、多来源取最大、原生正文跳过与不改输入" {
  let lb : @v3.LikeBadgeConfig = {
    ..Default::default(),
    enabled: true,
    min_display: 1U,
    hot_threshold: 1000U,
    normal_icon: "L",
    hot_icon: "H",
    separator: "|",
    compact_numbers: Some(false),
  }
  let native_body = Bytes::from_array([0x01, 0x02, 0x03])
  let native_rec : @v3.DanmakuRecord = {
    id: "native",
    data: Some({
      time: Some({ position_ms: 600U, duration_ms: None }),
      author: None,
      classification: None,
      appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::Native(native_body) }),
      send_time: None,
    }),
    content_digest: None,
  }
  let batch : @v3.DanmakuBundle = {
    ..empty_batch(),
    records: [
      mk_text_record("raw", 100U, "r"),
      mk_text_record("ext", 200U, "e"),
      mk_text_record("fb", 300U, "f"),
      mk_text_record("zero", 400U, "z"),
      native_rec,
    ],
    origins: [
      mk_test_origin(
        "o_raw_1",
        0U,
        [mk_test_ext("bili.elem", "{\"like_count\":777}")],
      ),
      mk_test_origin(
        "o_ext_1",
        1U,
        [mk_test_ext("platform.signals", "{\"like_count\":100,\"like\":150}")],
      ),
      mk_test_origin(
        "o_ext_2",
        2U,
        [mk_test_ext("other.signals", "{\"voteUp\":\"200\"}")],
      ),
    ],
    origin_metas: [
      mk_test_meta("bili"),
      mk_test_meta("bili"),
      mk_test_meta("youku"),
    ],
    origin_links: [
      mk_test_link("raw", ["o_raw_1"]),
      mk_test_link("ext", ["o_ext_1", "o_ext_2"]),
    ],
    weight_signals: [
      mk_signal("raw", 30.0, "dan_any.signal.like_count.raw"),
      mk_signal("raw", 0.4, "dan_any.signal.like_count"),
      mk_signal("ext", 0.5, "dan_any.signal.like_count"),
      mk_signal("fb", 0.5, "dan_any.signal.like_count"),
      mk_signal("zero", 0.0, "dan_any.signal.like_count"),
      mk_signal("native", 100.0, "dan_any.signal.like_count.raw"),
    ],
  }
  let snapshot = batch |> to_bytes
  let out = apply_transform(batch, { ..Default::default(), like_badge: Some(lb) })
  assert_eq(out.report.like_badges_applied, 3U)
  assert_eq(text_of_record(out.batch.records[0]), Some("r|L30"))
  assert_eq(text_of_record(out.batch.records[1]), Some("e|L200"))
  assert_eq(text_of_record(out.batch.records[2]), Some("f|L31"))
  assert_eq(text_of_record(out.batch.records[3]), Some("z"))
  assert_true(out.batch.records[3].content_digest is None)
  match out.batch.records[4].data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Native(b) => assert_eq(b, native_body)
            _ => fail("native body expected")
          }
        None => fail("content expected")
      }
    None => fail("data expected")
  }
  assert_true(out.batch.records[4].content_digest is None)
  assert_eq(batch |> to_bytes, snapshot)
  assert_true(batch.records[0].content_digest is None)
  assert_eq(text_of_record(batch.records[0]), Some("r"))
  for i in 0..<3 {
    let r = out.batch.records[i]
    match r.data {
      Some(d) => assert_eq(r.content_digest, Some(@digest.semantic_digest(d)))
      None => fail("missing data")
    }
  }
}
