// curation 测试：跨来源 ID 匹配 + 时间轴对齐建议（不修改批次）。

///|
fn ref_of(
  batch~ : String,
  record~ : String,
  origin~ : String = "",
  platform~ : String = "",
  danmaku~ : String = "",
  media~ : String = "",
  pos~ : UInt = 0U,
  digest~ : Bytes = Bytes::from_array([]),
  text~ : String = "",
) -> @v3.CurationSourceRef {
  @v3.CurationSourceRef::{
    batch_id: batch,
    record_id: record,
    origin_id: origin,
    platform,
    format: "",
    source_danmaku_id: danmaku,
    source_author_id: "",
    media_id: media,
    position_ms: pos,
    duration_ms: None,
    content_digest: digest,
    content_text: text,
  }
}

///|
fn default_config() -> @v3.CrossSourceMatchConfig {
  @v3.CrossSourceMatchConfig::{
    enabled: true,
    time_tolerance_ms: 100U,
    allow_digest_match: true,
    allow_text_match: true,
  }
}

///|
test "跨来源匹配：精确 OriginID / 平台弹幕 ID / 媒体+弹幕 ID" {
  let a = ref_of(batch="bili", record="r1", origin="o1", platform="bili", danmaku="1", media="m1")
  let b = ref_of(batch="qq", record="r2", origin="o1", platform="qq", danmaku="2", media="m2")
  assert_eq(match_kind(a, b, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN))
  let c = ref_of(batch="qq", record="r3", platform="bilibili", danmaku="1")
  let d = ref_of(batch="iqiyi", record="r4", platform="bilibili", danmaku="1")
  assert_eq(match_kind(c, d, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN))
  let e = ref_of(batch="a", record="r5", danmaku="x", media="m")
  let f = ref_of(batch="b", record="r6", danmaku="x", media="m")
  assert_eq(match_kind(e, f, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_MEDIA_DANMAKU))
  assert_eq(match_kind(e, e, default_config()), None)
}

///|
test "跨来源匹配：digest+时间容差 / 文本+时间容差" {
  let d = Bytes::from_array([1, 2, 3])
  let a = ref_of(batch="a", record="r1", pos=1000U, digest=d)
  let b = ref_of(batch="b", record="r2", pos=1050U, digest=d)
  assert_eq(match_kind(a, b, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_DIGEST_TIME))
  let c = ref_of(batch="a", record="r3", pos=1000U, text="hello")
  let e = ref_of(batch="b", record="r4", pos=1050U, text="hello")
  assert_eq(match_kind(c, e, default_config()), Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_TEXT_TIME))
}

///|
test "时间轴对齐：普通/百分比/范围过滤/饱和" {
  let a = ref_of(batch="a", record="r1", pos=1000U)
  let plain = @v3.TimelineAlignment::{ batch_id: "a", offset_ms: 2000, scale: false, position_min_ms: None, position_max_ms: None }
  assert_eq(align_position(a, plain), 3000U)
  let scale = @v3.TimelineAlignment::{ batch_id: "", offset_ms: 1000, scale: true, position_min_ms: None, position_max_ms: None }
  let with_duration = { ..a, duration_ms: Some(10000U) }
  assert_eq(align_position(with_duration, scale), 1100U)
  let range = @v3.TimelineAlignment::{ batch_id: "", offset_ms: 2000, scale: false, position_min_ms: Some(2000U), position_max_ms: None }
  assert_eq(align_position(a, range), 1000U)
  let neg = @v3.TimelineAlignment::{ batch_id: "", offset_ms: -5000, scale: false, position_min_ms: None, position_max_ms: None }
  assert_eq(align_position(a, neg), 0U)
}

///|
test "curate：产出匹配与调整报告，不修改输入" {
  let a = ref_of(batch="a", record="r1", origin="o", pos=1000U)
  let b = ref_of(batch="b", record="r2", origin="o", pos=1000U)
  let input : @v3.CurationInput = {
    records: [a, b],
    match_config: Some(default_config()),
    alignments: [@v3.TimelineAlignment::{ batch_id: "b", offset_ms: 500, scale: false, position_min_ms: None, position_max_ms: None }],
  }
  let report = curate(input)
  assert_eq(report.matches.length(), 1)
  assert_eq(report.adjustments.length(), 1)
  assert_eq(report.adjustments[0].adjusted_position_ms, 1500U)
  assert_eq(input.records[1].position_ms, 1000U)
}
