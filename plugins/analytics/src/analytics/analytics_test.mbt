// analytics 测试：热力图分桶（对齐 v2）+ 内容计数。

///|
fn batch_of(records : Array[@v3.DanmakuRecord]) -> @v3.DanmakuBundle {
  { records, origins: [], origin_links: [], attachments: [], preservation: None, weight_signals: [], relations: [], merge_groups: [], dedupe_report: None, header: None, origin_metas: [] }
}

///|
fn mk_record(id : String, data : @v3.Danmaku?) -> @v3.DanmakuRecord {
  { id, data, content_digest: None }
}

///|
fn mk_danmaku(
  body : @v3.DanmakuContent_Body,
  position : UInt?,
) -> @v3.Danmaku {
  let time : @v3.DanmakuTime? = match position {
    Some(p) => Some({ position_ms: p, duration_ms: None })
    None => None
  }
  {
    time,
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body, }),
    send_time: None,
  }
}

///|
fn record_at(id : String, position : UInt) -> @v3.DanmakuRecord {
  mk_record(id, Some(mk_danmaku(@v3.DanmakuContent_Body::Text("t"), Some(position))))
}

///|
fn record_text(id : String, text : String) -> @v3.DanmakuRecord {
  mk_record(id, Some(mk_danmaku(@v3.DanmakuContent_Body::Text(text), Some(0U))))
}

///|
fn heatmap_of(
  batch : @v3.DanmakuBundle,
  config : @v3.HeatmapConfig,
) -> @v3.HeatmapReport {
  match compute_heatmap(batch, config) {
    Ok(report) => report
    Err(e) => abort("unexpected heatmap error: \{e}")
  }
}

///|
fn heatmap_error(
  batch : @v3.DanmakuBundle,
  config : @v3.HeatmapConfig,
) -> String {
  match compute_heatmap(batch, config) {
    Ok(_) => abort("expected heatmap error")
    Err(e) => e
  }
}

///|
fn stats_of(
  batch : @v3.DanmakuBundle,
  config : @v3.ContentStatsConfig,
) -> @v3.ContentStatsReport {
  match compute_content_stats(batch, config) {
    Ok(report) => report
    Err(e) => abort("unexpected content stats error: \{e}")
  }
}

///|
fn stats_error(
  batch : @v3.DanmakuBundle,
  config : @v3.ContentStatsConfig,
) -> String {
  match compute_content_stats(batch, config) {
    Ok(_) => abort("expected content stats error")
    Err(e) => e
  }
}

///|
fn field_stats_of(
  batch : @v3.DanmakuBundle,
  config : @v3.FieldStatsConfig,
) -> @v3.FieldStatsReport {
  match compute_field_stats(batch, config) {
    Ok(report) => report
    Err(e) => abort("unexpected field stats error: \{e}")
  }
}

///|
fn field_stats_error(
  batch : @v3.DanmakuBundle,
  config : @v3.FieldStatsConfig,
) -> String {
  match compute_field_stats(batch, config) {
    Ok(_) => abort("expected field stats error")
    Err(e) => e
  }
}

///|
fn mk_danmaku_meta(
  text : String,
  appearance : @v3.Appearance?,
  author : @v3.Author?,
  classification : @v3.Classification?,
) -> @v3.Danmaku {
  {
    time: Some({ position_ms: 0U, duration_ms: None }),
    author,
    classification,
    appearance,
    content: Some({ body: @v3.DanmakuContent_Body::Text(text), }),
    send_time: None,
  }
}

///|
fn record_meta(
  id : String,
  appearance : @v3.Appearance?,
  author : @v3.Author?,
  classification : @v3.Classification?,
) -> @v3.DanmakuRecord {
  mk_record(id, Some(mk_danmaku_meta("t", appearance, author, classification)))
}

///|
fn font(
  size : UInt?,
  color : UInt?,
) -> @v3.FontStyle {
  {
    size_px: size,
    color_argb: color,
    opacity: None,
    bold: None,
    gradient: None,
  }
}

///|
fn appearance(
  placement : @v3.Placement,
  font_style : @v3.FontStyle?,
) -> @v3.Appearance {
  { placement, font: font_style }
}

///|
fn author(domain : String, id : String) -> @v3.Author {
  { id: Some({ domain, id, }) }
}

///|
fn sum_heatmap(points : Array[@v3.HeatmapPoint]) -> UInt {
  let mut total = 0U
  for point in points {
    total += point.count
  }
  total
}


///|
fn mk_record_at_time(id : String, position : UInt, send_sec : Int64?) -> @v3.DanmakuRecord {
  let time : @v3.DanmakuTime? = Some({ position_ms: position, duration_ms: None })
  let send_time : @protobuf.Timestamp? = match send_sec {
    Some(sec) => Some({ seconds: sec, nanos: 0 })
    None => None
  }
  {
    id,
    data: Some({
      time,
      author: None,
      classification: None,
      appearance: None,
      content: Some({ body: @v3.DanmakuContent_Body::Text("t"), }),
      send_time,
    }),
    content_digest: None,
  }
}

///|
fn mk_record_with_placement(id : String, placement : @v3.Placement?) -> @v3.DanmakuRecord {
  let app : @v3.Appearance? = match placement {
    Some(p) => Some({ placement: p, font: None })
    None => None
  }
  {
    id,
    data: Some({
      time: Some({ position_ms: 0U, duration_ms: None }),
      author: None,
      classification: None,
      appearance: app,
      content: Some({ body: @v3.DanmakuContent_Body::Text("t"), }),
      send_time: None,
    }),
    content_digest: None,
  }
}

///|
test "heatmap：空批次返回空 points" {
  let report = heatmap_of(batch_of([]), @v3.HeatmapConfig::default())
  assert_eq(report.points.length(), 0)
  assert_eq(report.input_count, 0U)
  assert_eq(report.granularity_ms, 1000U)
  assert_eq(report.video_duration_ms, 0U)
}

///|
test "heatmap：空批次即使指定时长也返回空 points" {
  let config : @v3.HeatmapConfig = { ..Default::default(),
    granularity_ms: None,
    video_duration_ms: Some(10000U),
    max_buckets: None,
  }
  let report = heatmap_of(batch_of([]), config)
  assert_eq(report.points.length(), 0)
  assert_eq(report.video_duration_ms, 10000U)
}

///|
test "heatmap：默认粒度 1 秒" {
  let batch = batch_of([record_at("a", 0U), record_at("b", 500U), record_at("c", 1500U)])
  let report = heatmap_of(batch, @v3.HeatmapConfig::default())
  assert_eq(report.points.length(), 2)
  assert_eq(report.points[0].time_ms, 0U)
  assert_eq(report.points[0].count, 2U)
  assert_eq(report.points[1].time_ms, 1000U)
  assert_eq(report.points[1].count, 1U)
  assert_eq(sum_heatmap(report.points), 3U)
}

///|
test "heatmap：自定义粒度 500ms" {
  let batch = batch_of([record_at("a", 0U), record_at("b", 500U), record_at("c", 1500U)])
  let config : @v3.HeatmapConfig = { ..Default::default(),
    granularity_ms: Some(500U),
    video_duration_ms: None,
    max_buckets: None,
  }
  let report = heatmap_of(batch, config)
  assert_eq(report.points.length(), 4)
  assert_eq(report.points[0].count, 1U)
  assert_eq(report.points[1].count, 1U)
  assert_eq(report.points[2].count, 0U)
  assert_eq(report.points[3].count, 1U)
  assert_eq(sum_heatmap(report.points), 3U)
}

///|
test "heatmap：自动计算视频时长并保留末端桶" {
  let batch = batch_of([record_at("a", 1000U), record_at("b", 5000U)])
  let report = heatmap_of(batch, @v3.HeatmapConfig::default())
  assert_eq(report.video_duration_ms, 5000U)
  assert_eq(report.points.length(), 6)
  assert_eq(report.points[0].count, 0U)
  assert_eq(report.points[1].count, 1U)
  assert_eq(report.points[5].count, 1U)
  assert_eq(sum_heatmap(report.points), 2U)
}

///|
test "heatmap：手动指定视频时长" {
  let batch = batch_of([record_at("a", 1000U), record_at("b", 2000U)])
  let config : @v3.HeatmapConfig = { ..Default::default(),
    granularity_ms: None,
    video_duration_ms: Some(10000U),
    max_buckets: None,
  }
  let report = heatmap_of(batch, config)
  assert_eq(report.points.length(), 11)
  assert_eq(sum_heatmap(report.points), 2U)
}

///|
test "heatmap：超出指定时长的记录被跳过" {
  let batch = batch_of([record_at("a", 1000U), record_at("b", 2000U), record_at("c", 10000U)])
  let config : @v3.HeatmapConfig = { ..Default::default(),
    granularity_ms: None,
    video_duration_ms: Some(5000U),
    max_buckets: None,
  }
  let report = heatmap_of(batch, config)
  assert_eq(report.points.length(), 6)
  assert_eq(sum_heatmap(report.points), 2U)
  assert_eq(report.counted_count, 2U)
  assert_eq(report.skipped_out_of_range_count, 1U)
}

///|
test "heatmap：缺失 data 或 time 的记录被跳过" {
  let no_time = mk_record("b", Some(mk_danmaku(@v3.DanmakuContent_Body::Text("t"), None)))
  let no_data = mk_record("c", None)
  let batch = batch_of([record_at("a", 1000U), no_time, no_data])
  let report = heatmap_of(batch, @v3.HeatmapConfig::default())
  assert_eq(report.input_count, 3U)
  assert_eq(report.counted_count, 1U)
  assert_eq(report.skipped_missing_time_count, 2U)
  assert_eq(report.points.length(), 2)
  assert_eq(sum_heatmap(report.points), 1U)
}

///|
test "heatmap：全部缺失 time 且自动时长时返回空 points" {
  let no_time = mk_record("a", Some(mk_danmaku(@v3.DanmakuContent_Body::Text("t"), None)))
  let report = heatmap_of(batch_of([no_time]), @v3.HeatmapConfig::default())
  assert_eq(report.points.length(), 0)
  assert_eq(report.input_count, 1U)
  assert_eq(report.skipped_missing_time_count, 1U)
}

///|
test "heatmap：只有 position=0 时仍产生一个桶" {
  let batch = batch_of([record_at("a", 0U)])
  let report = heatmap_of(batch, @v3.HeatmapConfig::default())
  assert_eq(report.video_duration_ms, 0U)
  assert_eq(report.points.length(), 1)
  assert_eq(report.points[0].time_ms, 0U)
  assert_eq(report.points[0].count, 1U)
}

///|
test "heatmap：granularity=0 自动按 duration/target_buckets 选粒度" {
  let batch = batch_of([record_at("a", 800U)])
  let config : @v3.HeatmapConfig = { ..Default::default(),
    granularity_ms: Some(0U),
    video_duration_ms: None,
    max_buckets: None,
    target_buckets: None,
  }
  let report = heatmap_of(batch, config)
  // ceil(800 / 400) = 2ms，桶数 = 800/2 + 1。
  assert_eq(report.granularity_ms, 2U)
  assert_eq(report.points.length(), 401)
}

///|
test "heatmap：granularity=0 + target_buckets 生效" {
  let batch = batch_of([record_at("a", 800U)])
  let config : @v3.HeatmapConfig = { ..Default::default(),
    granularity_ms: Some(0U),
    video_duration_ms: None,
    max_buckets: None,
    target_buckets: Some(100U),
  }
  let report = heatmap_of(batch, config)
  // ceil(800 / 100) = 8ms。
  assert_eq(report.granularity_ms, 8U)
  assert_eq(report.points.length(), 101)
}

///|
test "heatmap：显式 video_duration_ms=0 报错" {
  let config : @v3.HeatmapConfig = { ..Default::default(),
    granularity_ms: None,
    video_duration_ms: Some(0U),
    max_buckets: None,
  }
  assert_eq(heatmap_error(batch_of([]), config), "INVALID_VIDEO_DURATION")
}

///|
test "heatmap：超过 max_buckets 报错" {
  let batch = batch_of([record_at("a", 0U)])
  let config : @v3.HeatmapConfig = { ..Default::default(),
    granularity_ms: Some(1U),
    video_duration_ms: Some(10U),
    max_buckets: Some(2U),
  }
  assert_eq(heatmap_error(batch, config), "TOO_MANY_BUCKETS")
}

///|
test "heatmap：max_buckets 足够时正常输出" {
  let batch = batch_of([record_at("a", 0U)])
  let config : @v3.HeatmapConfig = { ..Default::default(),
    granularity_ms: Some(1U),
    video_duration_ms: Some(10U),
    max_buckets: Some(11U),
  }
  let report = heatmap_of(batch, config)
  assert_eq(report.points.length(), 11)
}

///|
test "heatmap：find_peak 取并列最早桶" {
  let batch = batch_of([
    record_at("a", 0U),
    record_at("b", 0U),
    record_at("c", 1000U),
    record_at("d", 1000U),
  ])
  let report = heatmap_of(batch, @v3.HeatmapConfig::default())
  match find_peak(report.points) {
    Some(peak) => {
      assert_eq(peak.time_ms, 0U)
      assert_eq(peak.count, 2U)
    }
    None => abort("expected peak")
  }
  assert_eq(find_peak([]), None)
}

///|
test "content：空批次返回空列表" {
  let report = stats_of(batch_of([]), @v3.ContentStatsConfig::default())
  assert_eq(report.items.length(), 0)
  assert_eq(report.input_count, 0U)
  assert_eq(report.top_n, 10U)
  assert_eq(report.min_count, 1U)
}

///|
test "content：按原串精确计数并降序输出" {
  let batch = batch_of([
    record_text("a", "哈哈"),
    record_text("b", "哈哈"),
    record_text("c", "你好"),
    record_text("d", "哈哈"),
    record_text("e", "你好"),
    record_text("f", "嗯"),
  ])
  let report = stats_of(batch, @v3.ContentStatsConfig::default())
  assert_eq(report.items.length(), 3)
  assert_eq(report.items[0].text, "哈哈")
  assert_eq(report.items[0].count, 3U)
  assert_eq(report.items[1].text, "你好")
  assert_eq(report.items[1].count, 2U)
  assert_eq(report.items[2].text, "嗯")
  assert_eq(report.items[2].count, 1U)
  assert_eq(report.distinct_content_count, 3U)
  assert_eq(report.counted_count, 6U)
}

///|
test "content：top_n 截断，min_count 过滤" {
  let batch = batch_of([
    record_text("a", "b"),
    record_text("b", "a"),
    record_text("c", "a"),
    record_text("d", "b"),
    record_text("e", "c"),
  ])
  let top1 : @v3.ContentStatsConfig = { ..Default::default(), top_n: Some(1U), min_count: None }
  let report1 = stats_of(batch, top1)
  assert_eq(report1.items.length(), 1)
  assert_eq(report1.items[0].text, "b")
  assert_eq(report1.items[0].count, 2U)

  let repeated : @v3.ContentStatsConfig = { ..Default::default(), top_n: None, min_count: Some(2U) }
  let report2 = stats_of(batch, repeated)
  assert_eq(report2.items.length(), 2)
  assert_eq(report2.items[0].text, "b")
  assert_eq(report2.items[1].text, "a")
  assert_eq(report2.distinct_content_count, 3U)
}

///|
test "content：计数并列时按首次出现顺序" {
  let batch = batch_of([
    record_text("a", "后出现"),
    record_text("b", "先出现"),
    record_text("c", "先出现"),
    record_text("d", "后出现"),
  ])
  let report = stats_of(batch, @v3.ContentStatsConfig::default())
  assert_eq(report.items[0].text, "后出现")
  assert_eq(report.items[1].text, "先出现")
}

///|
test "content：跳过非文本、缺失内容与空串" {
  let rich = mk_record(
    "b",
    Some(mk_danmaku(@v3.DanmakuContent_Body::RichText({ blocks: [] }), Some(0U))),
  )
  let native = mk_record(
    "c",
    Some(mk_danmaku(@v3.DanmakuContent_Body::Native(Bytes::from_array([0x01])), Some(0U))),
  )
  let not_set = mk_record("d", Some(mk_danmaku(@v3.DanmakuContent_Body::NotSet, Some(0U))))
  let no_content = mk_record(
    "e",
    Some({
      time: Some({ position_ms: 0U, duration_ms: None }),
      author: None,
      classification: None,
      appearance: None,
      content: None,
      send_time: None,
    }),
  )
  let no_data = mk_record("f", None)
  let empty = record_text("g", "")
  let batch = batch_of([record_text("a", "有效"), rich, native, not_set, no_content, no_data, empty])
  let report = stats_of(batch, @v3.ContentStatsConfig::default())
  assert_eq(report.input_count, 7U)
  assert_eq(report.counted_count, 1U)
  assert_eq(report.skipped_non_text_count, 3U)
  assert_eq(report.skipped_missing_content_count, 2U)
  assert_eq(report.skipped_empty_count, 1U)
  assert_eq(report.items.length(), 1)
  assert_eq(report.items[0].text, "有效")
}

///|
test "content：无 time 的记录仍参与内容统计" {
  let no_time = mk_record(
    "a",
    Some(mk_danmaku(@v3.DanmakuContent_Body::Text("无时间"), None)),
  )
  let report = stats_of(batch_of([no_time]), @v3.ContentStatsConfig::default())
  assert_eq(report.items.length(), 1)
  assert_eq(report.items[0].text, "无时间")
}

///|
test "content：top_n 或 min_count 显式为 0 报错" {
  let top_zero : @v3.ContentStatsConfig = { ..Default::default(), top_n: Some(0U), min_count: None }
  assert_eq(stats_error(batch_of([]), top_zero), "INVALID_TOP_N")
  let min_zero : @v3.ContentStatsConfig = { ..Default::default(), top_n: None, min_count: Some(0U) }
  assert_eq(stats_error(batch_of([]), min_zero), "INVALID_MIN_COUNT")
}

///|
test "content：空白串按原样计数" {
  let batch = batch_of([record_text("a", " "), record_text("b", " "), record_text("c", "  ")])
  let report = stats_of(batch, @v3.ContentStatsConfig::default())
  assert_eq(report.items.length(), 2)
  assert_eq(report.items[0].text, " ")
  assert_eq(report.items[0].count, 2U)
  assert_eq(report.items[1].text, "  ")
  assert_eq(report.items[1].count, 1U)
}

///|
test "field：空批次" {
  let report = field_stats_of(batch_of([]), @v3.FieldStatsConfig::default())
  assert_eq(report.input_count, 0U)
  assert_eq(report.placements.length(), 0)
  assert_eq(report.colors.length(), 0)
  assert_eq(report.font_sizes.length(), 0)
  assert_eq(report.tags.length(), 0)
  assert_eq(report.authors.length(), 0)
  assert_eq(report.platforms.length(), 0)
  assert_eq(report.distinct_placement_count, 0U)
  assert_eq(report.distinct_color_count, 0U)
  assert_eq(report.distinct_size_count, 0U)
  assert_eq(report.distinct_tag_count, 0U)
  assert_eq(report.distinct_author_count, 0U)
  assert_eq(report.distinct_platform_count, 0U)
  assert_eq(report.top_n, 10U)
  assert_eq(report.min_count, 1U)
}

///|
test "field：位置、颜色、字号分布" {
  let red = font(Some(25U), Some(0xFFFF0000U))
  let green = font(Some(30U), Some(0xFF00FF00U))
  let batch = batch_of([
    record_meta("a", Some(appearance(@v3.Placement::PLACEMENT_TOP, Some(red))), None, None),
    record_meta("b", Some(appearance(@v3.Placement::PLACEMENT_TOP, Some(red))), None, None),
    record_meta("c", Some(appearance(@v3.Placement::PLACEMENT_BOTTOM, Some(green))), None, None),
  ])
  let report = field_stats_of(batch, @v3.FieldStatsConfig::default())
  assert_eq(report.placements.length(), 2)
  assert_eq(report.placements[0].placement, @v3.Placement::PLACEMENT_TOP)
  assert_eq(report.placements[0].count, 2U)
  assert_eq(report.placements[1].placement, @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(report.placements[1].count, 1U)
  assert_eq(report.colors.length(), 2)
  assert_eq(report.colors[0].color_argb, 0xFFFF0000U)
  assert_eq(report.colors[0].count, 2U)
  assert_eq(report.colors[1].color_argb, 0xFF00FF00U)
  assert_eq(report.colors[1].count, 1U)
  assert_eq(report.font_sizes.length(), 2)
  assert_eq(report.font_sizes[0].size_px, 25U)
  assert_eq(report.font_sizes[0].count, 2U)
  assert_eq(report.font_sizes[1].size_px, 30U)
  assert_eq(report.font_sizes[1].count, 1U)
  assert_eq(report.distinct_placement_count, 2U)
  assert_eq(report.distinct_color_count, 2U)
  assert_eq(report.distinct_size_count, 2U)
  assert_eq(report.missing_appearance_count, 0U)
  assert_eq(report.missing_color_count, 0U)
  assert_eq(report.missing_size_count, 0U)
}

///|
test "field：标签分布与未标记计数" {
  let batch = batch_of([
    record_meta(
      "a", None, None,
      Some(@v3.Classification::{
        tags: [@v3.Tag::TAG_ADVANCED, @v3.Tag::TAG_SUBTITLE],
      }),
    ),
    record_meta(
      "b", None, None,
      Some(@v3.Classification::{ tags: [@v3.Tag::TAG_ADVANCED] }),
    ),
    record_meta("c", None, None, Some(@v3.Classification::{ tags: [] })),
    record_meta("d", None, None, None),
  ])
  let report = field_stats_of(batch, @v3.FieldStatsConfig::default())
  assert_eq(report.tags.length(), 2)
  assert_eq(report.tags[0].tag, @v3.Tag::TAG_ADVANCED)
  assert_eq(report.tags[0].count, 2U)
  assert_eq(report.tags[1].tag, @v3.Tag::TAG_SUBTITLE)
  assert_eq(report.tags[1].count, 1U)
  assert_eq(report.untagged_record_count, 2U)
  assert_eq(report.distinct_tag_count, 2U)
}

///|
test "field：作者 Top N 与缺失计数" {
  let no_id : @v3.Author = { id: None }
  let batch = batch_of([
    record_meta("a", None, Some(author("bili", "u1")), None),
    record_meta("b", None, Some(author("bili", "u1")), None),
    record_meta("c", None, Some(author("bili", "u2")), None),
    record_meta("d", None, Some(no_id), None),
    record_meta("e", None, None, None),
  ])
  let report = field_stats_of(batch, @v3.FieldStatsConfig::default())
  assert_eq(report.authors.length(), 2)
  assert_eq(report.authors[0].domain, "bili")
  assert_eq(report.authors[0].id, "u1")
  assert_eq(report.authors[0].count, 2U)
  assert_eq(report.authors[1].id, "u2")
  assert_eq(report.authors[1].count, 1U)
  assert_eq(report.distinct_author_count, 2U)
  assert_eq(report.missing_author_count, 2U)
}

///|
test "field：平台分布按首个来源归属" {
  let records = [
    record_meta("a", None, None, None),
    record_meta("b", None, None, None),
    record_meta("c", None, None, None),
    record_meta("d", None, None, None),
  ]
  let o1 : @v3.OriginRecord = {
    id: "o1", meta_index: 0U,
    source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None, extensions: [], platform_id: "",
  }
  let o2 : @v3.OriginRecord = {
    id: "o2", meta_index: 1U,
    source_danmaku: None, source_author: None,
    fidelity: None, imported_at_ms: None, extensions: [], platform_id: "",
  }
  let link_a : @v3.OriginLink = {
    record_id: "a",
    origins: [{ origin_id: "o1", locator: None, raw: None }],
  }
  let link_b : @v3.OriginLink = {
    record_id: "b",
    origins: [{ origin_id: "o1", locator: None, raw: None }],
  }
  let link_c : @v3.OriginLink = {
    record_id: "c",
    origins: [{ origin_id: "o2", locator: None, raw: None }],
  }
  let batch : @v3.DanmakuBundle = {
    records,
    origins: [o1, o2],
    origin_links: [link_a, link_b, link_c],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None, header: None,
    origin_metas: [
      { platform: "bili", format: "bili.xml", source_media: None, adapter_id: "dan_any.adapter.bili-xml", adapter_version: "0.1.0", default_fidelity: None, extensions: [] },
      { platform: "youku", format: "youku.json", source_media: None, adapter_id: "dan_any.adapter.youku-json", adapter_version: "0.1.0", default_fidelity: None, extensions: [] },
    ],
  }
  let report = field_stats_of(batch, @v3.FieldStatsConfig::default())
  assert_eq(report.platforms.length(), 2)
  assert_eq(report.platforms[0].platform, "bili")
  assert_eq(report.platforms[0].count, 2U)
  assert_eq(report.platforms[1].platform, "youku")
  assert_eq(report.platforms[1].count, 1U)
  assert_eq(report.distinct_platform_count, 2U)
  assert_eq(report.missing_platform_count, 1U)
}

///|
test "field：top_n 与 min_count 按组过滤，并列按首次出现" {
  let batch = batch_of([
    record_meta("a", Some(appearance(@v3.Placement::PLACEMENT_TOP, Some(font(None, Some(1U))))), Some(author("bili", "a")), None),
    record_meta("b", Some(appearance(@v3.Placement::PLACEMENT_TOP, Some(font(None, Some(2U))))), Some(author("bili", "b")), None),
    record_meta("c", Some(appearance(@v3.Placement::PLACEMENT_BOTTOM, Some(font(None, Some(1U))))), Some(author("bili", "a")), None),
    record_meta("d", Some(appearance(@v3.Placement::PLACEMENT_BOTTOM, Some(font(None, Some(2U))))), Some(author("bili", "b")), None),
    record_meta("e", None, Some(author("bili", "a")), None),
    record_meta("f", None, Some(author("bili", "c")), None),
  ])
  let top_two : @v3.FieldStatsConfig = { ..Default::default(), top_n: Some(2U), min_count: None }
  let report = field_stats_of(batch, top_two)
  assert_eq(report.colors.length(), 2)
  assert_eq(report.colors[0].color_argb, 1U)
  assert_eq(report.colors[0].count, 2U)
  assert_eq(report.colors[1].color_argb, 2U)
  assert_eq(report.colors[1].count, 2U)
  assert_eq(report.authors.length(), 2)
  assert_eq(report.authors[0].id, "a")
  assert_eq(report.authors[0].count, 3U)
  assert_eq(report.authors[1].id, "b")
  assert_eq(report.authors[1].count, 2U)
  assert_eq(report.distinct_author_count, 3U)

  let top_one : @v3.FieldStatsConfig = { ..Default::default(), top_n: Some(1U), min_count: None }
  let report2 = field_stats_of(batch, top_one)
  assert_eq(report2.colors.length(), 1)
  assert_eq(report2.colors[0].color_argb, 1U)
  assert_eq(report2.placements.length(), 1)
  assert_eq(report2.placements[0].placement, @v3.Placement::PLACEMENT_TOP)

  let repeated : @v3.FieldStatsConfig = { ..Default::default(), top_n: None, min_count: Some(2U) }
  let report3 = field_stats_of(batch, repeated)
  assert_eq(report3.authors.length(), 2)
  assert_eq(report3.authors[0].id, "a")
  assert_eq(report3.authors[1].id, "b")
  assert_eq(report3.colors.length(), 2)
}

///|
test "field：缺失外观与字体字段计数" {
  let batch = batch_of([
    record_meta("a", None, None, None),
    record_meta("b", Some(appearance(@v3.Placement::PLACEMENT_TOP, None)), None, None),
    record_meta(
      "c",
      Some(appearance(@v3.Placement::PLACEMENT_BOTTOM, Some(font(None, None)))),
      None,
      None,
    ),
  ])
  let report = field_stats_of(batch, @v3.FieldStatsConfig::default())
  assert_eq(report.placements.length(), 2)
  assert_eq(report.placements[0].placement, @v3.Placement::PLACEMENT_TOP)
  assert_eq(report.placements[0].count, 1U)
  assert_eq(report.placements[1].placement, @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(report.placements[1].count, 1U)
  assert_eq(report.colors.length(), 0)
  assert_eq(report.font_sizes.length(), 0)
  assert_eq(report.missing_appearance_count, 1U)
  assert_eq(report.missing_color_count, 3U)
  assert_eq(report.missing_size_count, 3U)
}

///|
test "field：top_n 或 min_count 显式为 0 报错" {
  let top_zero : @v3.FieldStatsConfig = { ..Default::default(), top_n: Some(0U), min_count: None }
  assert_eq(field_stats_error(batch_of([]), top_zero), "INVALID_TOP_N")
  let min_zero : @v3.FieldStatsConfig = { ..Default::default(), top_n: None, min_count: Some(0U) }
  assert_eq(field_stats_error(batch_of([]), min_zero), "INVALID_MIN_COUNT")
}

///|
test "filter：位置区间、send_time 区间" {
  let records = [
    mk_record_at_time("a", 100U, Some(1000L)),
    mk_record_at_time("b", 200U, Some(2000L)),
    mk_record_at_time("c", 300U, None),
  ]
  let filter : @v3.StatsFilter = {
    min_position_ms: Some(150U),
    max_position_ms: Some(250U),
    min_send_time_sec: Some(1000L),
    max_send_time_sec: Some(2000L),
    placements: [],
  }
  let (kept, dropped) = filter_records(records, filter)
  assert_eq(kept.length(), 1)
  assert_eq(kept[0].id, "b")
  assert_eq(dropped, 2U)
}

///|
test "filter：Placement 集合与非法配置" {
  let rec = mk_record_with_placement("top", Some(@v3.Placement::PLACEMENT_TOP))
  let only_scroll : @v3.StatsFilter = { ..Default::default(), placements: [@v3.Placement::PLACEMENT_SCROLL_RTL] }
  let (kept, _) = filter_records([rec], only_scroll)
  assert_eq(kept.length(), 0)
  let bad : @v3.StatsFilter = { ..Default::default(), min_position_ms: Some(10U), max_position_ms: Some(5U) }
  assert_eq(validate_filter(bad), Err("INVALID_FILTER"))
  let unspecified : @v3.StatsFilter = { ..Default::default(), placements: [@v3.Placement::PLACEMENT_UNSPECIFIED] }
  assert_eq(validate_filter(unspecified), Err("INVALID_FILTER"))
}

///|
test "流式：过滤与批量一致" {
  let records = [
    mk_record_at_time("a", 100U, Some(1000L)),
    mk_record_at_time("b", 200U, Some(2000L)),
    mk_record_at_time("c", 300U, Some(3000L)),
  ]
  let filter : @v3.StatsFilter = {
    ..Default::default(),
    min_position_ms: Some(200U),
    max_position_ms: Some(200U),
  }
  let config : @v3.HeatmapConfig = {
    ..Default::default(),
    granularity_ms: Some(100U),
    video_duration_ms: Some(400U),
    filter: Some(filter),
  }
  let batch_report = heatmap_of(batch_of(records), config)
  let stream = HeatmapStream::new(100U, 400U, 100U, filter=filter).unwrap()
  for r in records { stream.consume(r) }
  let stream_report = stream.finish()
  assert_eq(stream_report.counted_count, batch_report.counted_count)
  assert_eq(stream_report.filtered_out_count, 2U)
  assert_eq(sum_heatmap(stream_report.points), sum_heatmap(batch_report.points))
}

///|
fn daily_of(batch : @v3.DanmakuBundle, config : @v3.DailyHeatmapConfig) -> @v3.DailyHeatmapReport {
  match compute_daily_heatmap(batch, config) {
    Ok(report) => report
    Err(e) => abort("unexpected daily error: \{e}")
  }
}

///|
fn daily_error(batch : @v3.DanmakuBundle, config : @v3.DailyHeatmapConfig) -> String {
  match compute_daily_heatmap(batch, config) {
    Ok(_) => abort("expected daily error")
    Err(e) => e
  }
}

///|
test "daily：本地时区日界、密集零天、缺 send_time 计数" {
  @env.set_env_string("TZ_OFFSET_SECONDS", "28800")
  @env.set_env_string("TZ", "UTC+08:00")
  let records = [
    mk_record_at_time("a", 0U, Some(1704069000L)), // 2024-01-01T00:30Z → 2024-01-01 +08
    mk_record_at_time("b", 0U, Some(1704240000L)), // 2024-01-03T04:00Z → 2024-01-03 +08
    mk_record_at_time("c", 0U, None),
  ]
  let report = daily_of(batch_of(records), {
    ..Default::default(),
    start_date: Some("2024-01-01"),
    end_date: Some("2024-01-03"),
  })
  assert_eq(report.days.length(), 3)
  assert_eq(report.days[0].date, "2024-01-01")
  assert_eq(report.days[0].count, 1U)
  assert_eq(report.days[1].count, 0U)
  assert_eq(report.days[2].count, 1U)
  assert_eq(report.skipped_no_send_time_count, 1U)
  assert_eq(report.timezone_id, "UTC+08:00")
  assert_eq(report.counted_count, 2U)
  @env.clear_env()
}

///|
test "daily：无有效记录返回空 days；非法日期与倒置范围报错" {
  @env.clear_env()
  let empty = daily_of(batch_of([]), Default::default())
  assert_eq(empty.days.length(), 0)
  assert_eq(daily_error(batch_of([]), { ..Default::default(), start_date: Some("bad") }), "INVALID_DATE")
  assert_eq(daily_error(batch_of([]), {
    ..Default::default(),
    start_date: Some("2024-01-03"),
    end_date: Some("2024-01-01"),
  }), "INVALID_DATE_RANGE")
}

///|
test "daily：自动范围与密集跨度无上限" {
  @env.set_env_string("TZ_OFFSET_SECONDS", "0")
  @env.set_env_string("TZ", "UTC")
  let records = [
    mk_record_at_time("a", 0U, Some(1704067200L)), // 2024-01-01
    mk_record_at_time("b", 0U, Some(1735689600L)), // 2025-01-01
  ]
  let report = daily_of(batch_of(records), Default::default())
  assert_eq(report.days.length(), 367)
  assert_eq(report.days[0].date, "2024-01-01")
  assert_eq(report.days[366].date, "2025-01-01")
  @env.clear_env()
}

///|
test "daily 流式与批量一致" {
  @env.set_env_string("TZ_OFFSET_SECONDS", "0")
  @env.set_env_string("TZ", "UTC")
  let records = [
    mk_record_at_time("a", 0U, Some(1704067200L)),
    mk_record_at_time("b", 0U, Some(1704153600L)),
    mk_record_at_time("c", 0U, None),
  ]
  let batch = batch_of(records)
  let config : @v3.DailyHeatmapConfig = {
    ..Default::default(),
    start_date: Some("2024-01-01"),
    end_date: Some("2024-01-02"),
  }
  let expected = daily_of(batch, config)
  let stream = DailyHeatmapStream::new()
  for r in records { stream.consume(r) }
  let actual = stream.finish(start_date=Some("2024-01-01"), end_date=Some("2024-01-02")).unwrap()
  assert_eq(actual.days.length(), expected.days.length())
  assert_eq(actual.counted_count, expected.counted_count)
  assert_eq(actual.skipped_no_send_time_count, expected.skipped_no_send_time_count)
  assert_eq(actual.timezone_id, expected.timezone_id)
  assert_eq(actual.days[0].count, expected.days[0].count)
  assert_eq(actual.days[1].count, expected.days[1].count)
  @env.clear_env()
}

///|
fn[T : @lib.Write] to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///|
test "plugin_manifest：声明五个方法的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.analytics")
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 5)
  let expected = [
    ("heatmap", "dan_any.v3.HeatmapConfig", "dan_any.v3.HeatmapReport"),
    ("content_stats", "dan_any.v3.ContentStatsConfig", "dan_any.v3.ContentStatsReport"),
    ("field_stats", "dan_any.v3.FieldStatsConfig", "dan_any.v3.FieldStatsReport"),
    ("find_peak", "dan_any.v3.HeatmapConfig", "dan_any.v3.HeatmapPoint"),
    ("daily_heatmap", "dan_any.v3.DailyHeatmapConfig", "dan_any.v3.DailyHeatmapReport"),
  ]
  for i in 0..<expected.length() {
    let spec = manifest.methods[i]
    assert_eq(spec.name, expected[i].0)
    assert_eq(spec.input_type, "dan_any.v3.DanmakuBundle")
    assert_eq(spec.config_type, expected[i].1)
    assert_eq(spec.report_type, expected[i].2)
    assert_eq(spec.returns_bundle, false)
    assert_eq(spec.resumable, true)
  }
}

///|
test "run_plugin / 会话：错误 plugin_id 返回 UNKNOWN_PLUGIN" {
  let bundle = batch_of([record_at("a", 1000U)])
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "wrong-plugin",
    method_: "heatmap",
    payload: bundle |> to_bytes,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
  let session = AnalyticsPluginSession::new(req)
  match session.step(1) {
    @adapter_api.ExportStep::Done(bytes) => {
      let sresp = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(bytes))
      assert_eq(sresp.status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
    }
    @adapter_api.ExportStep::Running(_, _) => abort("expected Done")
  }
}

///|
test "run_plugin / PluginResponse 往返：heatmap 产出 report 不产出 bundle" {
  let bundle = batch_of([record_at("a", 1000U), record_at("b", 1500U)])
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: "dan_any.plugin.analytics",
    method_: "heatmap",
    payload: bundle |> to_bytes,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  assert_eq(resp.output_bundle, Bytes::make(0, b'\x00'))
  let report = @v3.HeatmapReport::read(@lib.BytesReader::from_bytes(resp.report))
  assert_eq(report.input_count, 2U)
  let resp2 = @v3.PluginResponse::read(@lib.BytesReader::from_bytes(resp |> to_bytes))
  assert_eq(resp2.status, resp.status)
  assert_eq(resp2.report, resp.report)
  let req2 = @v3.PluginRequest::read(@lib.BytesReader::from_bytes(req |> to_bytes))
  assert_eq(req2.plugin_id, req.plugin_id)
  assert_eq(req2.method_, req.method_)
  assert_eq(req2.payload, req.payload)
}
