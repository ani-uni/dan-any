// analytics 插件：时间轴热力图与内容计数。

const ANALYTICS_PLUGIN_ID : String = "dan_any.plugin.analytics"

const HEATMAP_ALGO_ID : String = "dan_any.plugin.analytics.heatmap"

const HEATMAP_ALGO_VERSION : String = "1"

const CONTENT_STATS_ALGO_ID : String = "dan_any.plugin.analytics.content-stats"

const CONTENT_STATS_ALGO_VERSION : String = "1"

const FIELD_STATS_ALGO_ID : String = "dan_any.plugin.analytics.field-stats"

const FIELD_STATS_ALGO_VERSION : String = "1"

const DEFAULT_GRANULARITY_MS : UInt = 1000U

const DEFAULT_TARGET_BUCKETS : UInt = 400U

const DEFAULT_MAX_BUCKETS : UInt = 1000000U

const DEFAULT_TOP_N : UInt = 10U

const DEFAULT_MIN_COUNT : UInt = 1U

///| 可选正数参数：缺省取默认值，显式为 0 返回错误码。
fn positive_or_default(
  value : UInt?,
  default : UInt,
  error_code : String,
) -> Result[UInt, String] {
  match value {
    Some(v) => if v == 0U { Err(error_code) } else { Ok(v) }
    None => Ok(default)
  }
}

///|
fn[T] top_items(
  items : Array[(T, UInt, UInt)],
  top_n : UInt,
  min_count : UInt,
) -> Array[(T, UInt, UInt)] {
  let filtered : Array[(T, UInt, UInt)] = []
  for item in items {
    if item.1 >= min_count {
      filtered.push(item)
    }
  }
  filtered.sort_by(fn(a, b) {
    if a.1 > b.1 {
      -1
    } else if a.1 < b.1 {
      1
    } else if a.2 < b.2 {
      -1
    } else if a.2 > b.2 {
      1
    } else {
      0
    }
  })
  let limit = if top_n.to_uint64() < filtered.length().to_uint64() {
    top_n.reinterpret_as_int()
  } else {
    filtered.length()
  }
  let result : Array[(T, UInt, UInt)] = []
  for i in 0..<limit {
    result.push(filtered[i])
  }
  result
}

///|
fn empty_heatmap_report(
  granularity : UInt,
  duration : UInt,
  input_count : UInt,
  missing_time : UInt,
) -> @v3.HeatmapReport {
  {
    points: [],
    input_count,
    counted_count: 0U,
    skipped_missing_time_count: missing_time,
    skipped_out_of_range_count: 0U,
    granularity_ms: granularity,
    video_duration_ms: duration,
    algorithm_id: HEATMAP_ALGO_ID,
    algorithm_version: HEATMAP_ALGO_VERSION,
    filtered_out_count: 0U,
  }
}

///| 热力图粒度：未设置 = 1000ms；0 = 自动（按 duration / target_buckets）；正数原样。
fn resolve_granularity(
  value : UInt?,
  duration : UInt,
  target_buckets : UInt,
) -> UInt {
  match value {
    Some(v) =>
      if v == 0U {
        let target = if target_buckets == 0U {
          DEFAULT_TARGET_BUCKETS
        } else {
          target_buckets
        }
        let target64 = target.to_uint64()
        let duration64 = duration.to_uint64()
        let buckets = if duration64 == 0UL {
          1UL
        } else {
          (duration64 + target64 - 1UL) / target64
        }
        if buckets > 0xFFFFFFFFUL {
          0xFFFFFFFFU
        } else {
          buckets.to_int().reinterpret_as_uint()
        }
      } else {
        v
      }
    None => DEFAULT_GRANULARITY_MS
  }
}

///| 时间轴热力图：按 granularity 分桶计数。
pub fn compute_heatmap(
  batch : @v3.DanmakuBundle,
  config : @v3.HeatmapConfig,
) -> Result[@v3.HeatmapReport, String] {
  let max_buckets = match config.max_buckets {
    Some(v) => v
    None => DEFAULT_MAX_BUCKETS
  }
  match validate_filter(filter_or_default(config.filter)) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let (records, filtered_out_count) = filter_records(batch.records, filter_or_default(config.filter))
  let mut max_position = 0U
  let mut missing_time = 0U
  let mut __pi = 0
  for record in records {
    __pi += 1
    if __pi % 100 == 0 { @progress.report_current(__pi, records.length()) }
    match record.data {
      Some(data) =>
        match data.time {
          Some(time) =>
            if time.position_ms > max_position {
              max_position = time.position_ms
            }
          None => missing_time += 1U
        }
      None => missing_time += 1U
    }
  }
  let duration = match config.video_duration_ms {
    Some(v) => if v == 0U { return Err("INVALID_VIDEO_DURATION") } else { v }
    None => max_position
  }
  let granularity = resolve_granularity(
    config.granularity_ms,
    duration,
    config.target_buckets.unwrap_or(DEFAULT_TARGET_BUCKETS),
  )
  let input_count = batch.records.length().reinterpret_as_uint()
  if input_count == 0U {
    return Ok(empty_heatmap_report(granularity, duration, 0U, 0U))
  }
  if config.video_duration_ms is None && missing_time == input_count {
    return Ok(empty_heatmap_report(granularity, duration, input_count, missing_time))
  }
  let bucket_count_64 = duration.to_uint64() / granularity.to_uint64() + 1UL
  if bucket_count_64 > max_buckets.to_uint64() {
    return Err("TOO_MANY_BUCKETS")
  }
  let bucket_count = bucket_count_64.to_int()
  let buckets = Array::make(bucket_count, 0U)
  let mut counted = 0U
  let mut out_of_range = 0U
  let mut __pi = 0
  for record in records {
    __pi += 1
    if __pi % 100 == 0 { @progress.report_current(__pi, records.length()) }
    match record.data {
      Some(data) =>
        match data.time {
          Some(time) =>
            if time.position_ms > duration {
              out_of_range += 1U
            } else {
              let index = (time.position_ms / granularity).reinterpret_as_int()
              buckets[index] += 1U
              counted += 1U
            }
          None => ()
        }
      None => ()
    }
  }
  let points : Array[@v3.HeatmapPoint] = []
  for i in 0..<bucket_count {
    points.push({
      time_ms: (i.to_uint64() * granularity.to_uint64()).to_uint(),
      count: buckets[i],
    })
  }
  let report : @v3.HeatmapReport = {
    points,
    input_count,
    counted_count: counted,
    skipped_missing_time_count: missing_time,
    skipped_out_of_range_count: out_of_range,
    granularity_ms: granularity,
    video_duration_ms: duration,
    algorithm_id: HEATMAP_ALGO_ID,
    algorithm_version: HEATMAP_ALGO_VERSION,
    filtered_out_count,
  }
  // 上报完成（只有注册了监听才有开销）
  @progress.report_current(batch.records.length(), batch.records.length())
  Ok(report)
}

///| 返回计数最大的桶；并列时取最早桶。
pub fn find_peak(points : Array[@v3.HeatmapPoint]) -> @v3.HeatmapPoint? {
  if points.length() == 0 {
    return None
  }
  let mut peak = points[0]
  for i in 1..<points.length() {
    if points[i].count > peak.count {
      peak = points[i]
    }
  }
  Some(peak)
}

///| 字段分布统计：位置、颜色、字号、标签、作者、平台。
pub fn compute_field_stats(
  batch : @v3.DanmakuBundle,
  config : @v3.FieldStatsConfig,
) -> Result[@v3.FieldStatsReport, String] {
  let top_n = match positive_or_default(config.top_n, DEFAULT_TOP_N, "INVALID_TOP_N") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let min_count = match positive_or_default(
    config.min_count,
    DEFAULT_MIN_COUNT,
    "INVALID_MIN_COUNT",
  ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let placement_counts : Map[UInt, UInt] = Map([])
  let color_counts : Map[UInt, UInt] = Map([])
  let size_counts : Map[UInt, UInt] = Map([])
  let tag_counts : Map[UInt, UInt] = Map([])
  let author_counts : Map[String, (String, String, UInt)] = Map([])
  let platform_counts : Map[String, UInt] = Map([])
  let mut missing_appearance = 0U
  let mut missing_color = 0U
  let mut missing_size = 0U
  let mut untagged = 0U
  let mut missing_author = 0U
  let mut missing_platform = 0U
  let origin_by_id : Map[String, @v3.OriginRecord] = Map([])
  for origin in batch.origins {
    origin_by_id[origin.id] = origin
  }
  let platform_by_record : Map[String, String] = Map([])
  for link in batch.origin_links {
    if !platform_by_record.contains(link.record_id) {
      for attachment in link.origins {
        match origin_by_id.get(attachment.origin_id) {
          Some(origin) => {
            let p = @json_ext.origin_platform(batch.origin_metas, origin)
            if !p.is_empty() {
              platform_by_record[link.record_id] = p
              break
            }
          }
          None => ()
        }
      }
    }
  }
  match validate_filter(filter_or_default(config.filter)) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let (records, filtered_out_count) = filter_records(batch.records, filter_or_default(config.filter))
  let mut __pi = 0
  for record in records {
    __pi += 1
    if __pi % 100 == 0 { @progress.report_current(__pi, records.length()) }
    match record.data {
      Some(data) => {
        match data.appearance {
          Some(appearance) => {
            let placement_code = appearance.placement.to_enum().0
            match placement_counts.get(placement_code) {
              Some(count) => placement_counts[placement_code] = count + 1U
              None => placement_counts[placement_code] = 1U
            }
            match appearance.font {
              Some(font) => {
                match font.color_argb {
                  Some(color) =>
                    match color_counts.get(color) {
                      Some(count) => color_counts[color] = count + 1U
                      None => color_counts[color] = 1U
                    }
                  None => missing_color += 1U
                }
                match font.size_px {
                  Some(size) =>
                    match size_counts.get(size) {
                      Some(count) => size_counts[size] = count + 1U
                      None => size_counts[size] = 1U
                    }
                  None => missing_size += 1U
                }
              }
              None => {
                missing_color += 1U
                missing_size += 1U
              }
            }
          }
          None => {
            missing_appearance += 1U
            missing_color += 1U
            missing_size += 1U
          }
        }
        match data.classification {
          Some(classification) =>
            if classification.tags.length() > 0 {
              for tag in classification.tags {
                let tag_code = tag.to_enum().0
                match tag_counts.get(tag_code) {
                  Some(count) => tag_counts[tag_code] = count + 1U
                  None => tag_counts[tag_code] = 1U
                }
              }
            } else {
              untagged += 1U
            }
          None => untagged += 1U
        }
        match data.author {
          Some(author) =>
            match author.id {
              Some(id) => {
                let key = "\{id.domain.length()}:\{id.domain}\{id.id.length()}:\{id.id}"
                match author_counts.get(key) {
                  Some((domain, author_id, count)) =>
                    author_counts[key] = (domain, author_id, count + 1U)
                  None => author_counts[key] = (id.domain, id.id, 1U)
                }
              }
              None => missing_author += 1U
            }
          None => missing_author += 1U
        }
      }
      None => {
        missing_appearance += 1U
        missing_color += 1U
        missing_size += 1U
        untagged += 1U
        missing_author += 1U
      }
    }
    match platform_by_record.get(record.id) {
      Some(platform) =>
        match platform_counts.get(platform) {
          Some(count) => platform_counts[platform] = count + 1U
          None => platform_counts[platform] = 1U
        }
      None => missing_platform += 1U
    }
  }
  let placement_items : Array[(@v3.Placement, UInt, UInt)] = []
  let mut placement_index = 0U
  for (code, count) in placement_counts {
    placement_items.push((@v3.Placement::from_enum(@lib.Enum(code)), count, placement_index))
    placement_index += 1U
  }
  let placements : Array[@v3.PlacementCount] = []
  for item in top_items(placement_items, top_n, min_count) {
    placements.push({ placement: item.0, count: item.1 })
  }
  let color_items : Array[(UInt, UInt, UInt)] = []
  let mut color_index = 0U
  for (color, count) in color_counts {
    color_items.push((color, count, color_index))
    color_index += 1U
  }
  let colors : Array[@v3.ColorCount] = []
  for item in top_items(color_items, top_n, min_count) {
    colors.push({ color_argb: item.0, count: item.1 })
  }
  let size_items : Array[(UInt, UInt, UInt)] = []
  let mut size_index = 0U
  for (size, count) in size_counts {
    size_items.push((size, count, size_index))
    size_index += 1U
  }
  let font_sizes : Array[@v3.SizeCount] = []
  for item in top_items(size_items, top_n, min_count) {
    font_sizes.push({ size_px: item.0, count: item.1 })
  }
  let tag_items : Array[(@v3.Tag, UInt, UInt)] = []
  let mut tag_index = 0U
  for (code, count) in tag_counts {
    tag_items.push((@v3.Tag::from_enum(@lib.Enum(code)), count, tag_index))
    tag_index += 1U
  }
  let tags : Array[@v3.TagCount] = []
  for item in top_items(tag_items, top_n, min_count) {
    tags.push({ tag: item.0, count: item.1 })
  }
  let author_items : Array[((String, String), UInt, UInt)] = []
  let mut author_index = 0U
  for (_, value) in author_counts {
    author_items.push(((value.0, value.1), value.2, author_index))
    author_index += 1U
  }
  let authors : Array[@v3.AuthorCount] = []
  for item in top_items(author_items, top_n, min_count) {
    authors.push({ domain: item.0.0, id: item.0.1, count: item.1 })
  }
  let platform_items : Array[(String, UInt, UInt)] = []
  let mut platform_index = 0U
  for (platform, count) in platform_counts {
    platform_items.push((platform, count, platform_index))
    platform_index += 1U
  }
  let platforms : Array[@v3.PlatformCount] = []
  for item in top_items(platform_items, top_n, min_count) {
    platforms.push({ platform: item.0, count: item.1 })
  }
  Ok({
    placements,
    colors,
    font_sizes,
    tags,
    authors,
    platforms,
    input_count: batch.records.length().reinterpret_as_uint(),
    missing_appearance_count: missing_appearance,
    missing_color_count: missing_color,
    missing_size_count: missing_size,
    untagged_record_count: untagged,
    missing_author_count: missing_author,
    missing_platform_count: missing_platform,
    distinct_placement_count: placement_counts.length().reinterpret_as_uint(),
    distinct_color_count: color_counts.length().reinterpret_as_uint(),
    distinct_size_count: size_counts.length().reinterpret_as_uint(),
    distinct_tag_count: tag_counts.length().reinterpret_as_uint(),
    distinct_author_count: author_counts.length().reinterpret_as_uint(),
    distinct_platform_count: platform_counts.length().reinterpret_as_uint(),
    top_n,
    min_count,
    algorithm_id: FIELD_STATS_ALGO_ID,
    algorithm_version: FIELD_STATS_ALGO_VERSION,
    filtered_out_count,
  })
}

///| 内容计数：只统计纯文本，按原串精确匹配。
pub fn compute_content_stats(
  batch : @v3.DanmakuBundle,
  config : @v3.ContentStatsConfig,
) -> Result[@v3.ContentStatsReport, String] {
  let top_n = match positive_or_default(config.top_n, DEFAULT_TOP_N, "INVALID_TOP_N") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let min_count = match positive_or_default(
    config.min_count,
    DEFAULT_MIN_COUNT,
    "INVALID_MIN_COUNT",
  ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let counts : Map[String, UInt] = Map([])
  let order : Array[String] = []
  let mut counted = 0U
  let mut missing_content = 0U
  let mut non_text = 0U
  let mut empty_text = 0U
  match validate_filter(filter_or_default(config.filter)) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let (records, filtered_out_count) = filter_records(batch.records, filter_or_default(config.filter))
  let mut __pi = 0
  for record in records {
    __pi += 1
    if __pi % 100 == 0 { @progress.report_current(__pi, records.length()) }
    match record.data {
      Some(data) =>
        match data.content {
          Some(content) =>
            match content.body {
              @v3.DanmakuContent_Body::Text(text) =>
                if text.is_empty() {
                  empty_text += 1U
                } else {
                  counted += 1U
                  match counts.get(text) {
                    Some(c) => counts[text] = c + 1U
                    None => {
                      counts[text] = 1U
                      order.push(text)
                    }
                  }
                }
              @v3.DanmakuContent_Body::RichText(_) => non_text += 1U
              @v3.DanmakuContent_Body::Native(_) => non_text += 1U
              @v3.DanmakuContent_Body::NotSet => non_text += 1U
            }
          None => missing_content += 1U
        }
      None => missing_content += 1U
    }
  }
  let candidates : Array[(String, UInt, UInt)] = []
  for i in 0..<order.length() {
    let text = order[i]
    let count = match counts.get(text) {
      Some(c) => c
      None => 0U
    }
    if count >= min_count {
      candidates.push((text, count, i.reinterpret_as_uint()))
    }
  }
  candidates.sort_by(fn(a, b) {
    if a.1 > b.1 {
      -1
    } else if a.1 < b.1 {
      1
    } else if a.2 < b.2 {
      -1
    } else if a.2 > b.2 {
      1
    } else {
      0
    }
  })
  let items : Array[@v3.ContentCount] = []
  let limit = if top_n.to_uint64() < candidates.length().to_uint64() {
    top_n.reinterpret_as_int()
  } else {
    candidates.length()
  }
  for i in 0..<limit {
    items.push({ text: candidates[i].0, count: candidates[i].1 })
  }
  Ok({
    items,
    input_count: batch.records.length().reinterpret_as_uint(),
    counted_count: counted,
    skipped_missing_content_count: missing_content,
    skipped_non_text_count: non_text,
    skipped_empty_count: empty_text,
    distinct_content_count: order.length().reinterpret_as_uint(),
    top_n,
    min_count,
    algorithm_id: CONTENT_STATS_ALGO_ID,
    algorithm_version: CONTENT_STATS_ALGO_VERSION,
    filtered_out_count,
  })
}

///| 构造错误响应（其余字段用默认值）。
fn error_response(status : @v3.PluginStatus, message : String) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error: message }
}

///| 解包 protobuf 字节 → 消息（编码错误包装成 Result）。
fn[T : @lib.Read] decode_message(bytes : Bytes) -> Result[T, Error] {
  try Ok(@lib.Read::read(@lib.BytesReader::from_bytes(bytes))) catch { e => Err(e) }
}

///| 消息 → protobuf 字节（编码失败返回 None）。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///| 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(ANALYTICS_PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "heatmap",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.HeatmapConfig",
      "dan_any.v3.HeatmapReport",
      false,
      true,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "content_stats",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.ContentStatsConfig",
      "dan_any.v3.ContentStatsReport",
      false,
      true,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "field_stats",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.FieldStatsConfig",
      "dan_any.v3.FieldStatsReport",
      false,
      true,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "find_peak",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.HeatmapConfig",
      "dan_any.v3.HeatmapPoint",
      false,
      true,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "daily_heatmap",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.DailyHeatmapConfig",
      "dan_any.v3.DailyHeatmapReport",
      false,
      true,
    ),
  ])
}

///| 统一插件入口：按 req.method_ 分发到已有计算函数。
///| find_peak 没有专用 envelope 字段：简化为从 bundle 计算热力图，再取峰值；
///| 空 bundle / 无点返回空 report。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  @progress.set_current_name("\{req.plugin_id}:\{req.method_}")
  if req.plugin_id != ANALYTICS_PLUGIN_ID {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  // env 随请求传递：JS 下插件子路径与主核心是独立 MoonBit 模块实例，各自持有 env store。
  for entry in req.env_entries {
    @env.set_env(entry.key, entry.value)
  }
  let batch_res : Result[@v3.DanmakuBundle, Error] = decode_message(req.payload)
  let batch = match batch_res {
    Ok(v) => v
    Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "batch decode failed")
  }
  match req.method_ {
    "heatmap" => {
      let config : @v3.HeatmapConfig = if req.config.length() == 0 {
        Default::default()
      } else {
        let r : Result[@v3.HeatmapConfig, Error] = decode_message(req.config)
        match r {
          Ok(v) => v
          Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
        }
      }
      // 复用批量实现的完整语义（配置校验、空输入早退、duration=max_position、桶数上限）；
      // streaming.mbt 的 HeatmapStream 供真正的逐条流式调用方使用。
      let report = match compute_heatmap(batch, config) {
        Ok(v) => v
        Err(e) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e)
      }
      let bytes = match encode_message(report) {
        Some(v) => v
        None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
      }
      @v3.PluginResponse::{
        ..Default::default(),
        status: @v3.PluginStatus::PLUGIN_STATUS_OK,
        report: bytes,
      }
    }
    "content_stats" => {
      let config : @v3.ContentStatsConfig = if req.config.length() == 0 {
        Default::default()
      } else {
        let r : Result[@v3.ContentStatsConfig, Error] = decode_message(req.config)
        match r {
          Ok(v) => v
          Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
        }
      }
      // 复用批量实现的完整语义（top_n/min_count 校验、并列排序等）；
      // streaming.mbt 的 ContentStatsStream 供真正的逐条流式调用方使用。
      let report = match compute_content_stats(batch, config) {
        Ok(v) => v
        Err(e) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e)
      }
      let bytes = match encode_message(report) {
        Some(v) => v
        None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
      }
      @v3.PluginResponse::{
        ..Default::default(),
        status: @v3.PluginStatus::PLUGIN_STATUS_OK,
        report: bytes,
      }
    }
    "field_stats" => {
      let config : @v3.FieldStatsConfig = if req.config.length() == 0 {
        Default::default()
      } else {
        let r : Result[@v3.FieldStatsConfig, Error] = decode_message(req.config)
        match r {
          Ok(v) => v
          Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
        }
      }
      let report = match compute_field_stats(batch, config) {
        Ok(v) => v
        Err(e) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e)
      }
      let bytes = match encode_message(report) {
        Some(v) => v
        None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
      }
      @v3.PluginResponse::{
        ..Default::default(),
        status: @v3.PluginStatus::PLUGIN_STATUS_OK,
        report: bytes,
      }
    }
    "find_peak" => {
      let config : @v3.HeatmapConfig = if req.config.length() == 0 {
        Default::default()
      } else {
        let r : Result[@v3.HeatmapConfig, Error] = decode_message(req.config)
        match r {
          Ok(v) => v
          Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
        }
      }
      let heatmap = match compute_heatmap(batch, config) {
        Ok(v) => v
        Err(e) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e)
      }
      let peak = match find_peak(heatmap.points) {
        Some(p) => p
        None => @v3.HeatmapPoint::{ time_ms: 0U, count: 0U }
      }
      let bytes = match encode_message(peak) {
        Some(v) => v
        None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
      }
      @v3.PluginResponse::{
        ..Default::default(),
        status: @v3.PluginStatus::PLUGIN_STATUS_OK,
        report: bytes,
      }
    }
    "daily_heatmap" => {
      let config : @v3.DailyHeatmapConfig = if req.config.length() == 0 {
        Default::default()
      } else {
        let r : Result[@v3.DailyHeatmapConfig, Error] = decode_message(req.config)
        match r {
          Ok(v) => v
          Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
        }
      }
      let report = match compute_daily_heatmap(batch, config) {
        Ok(v) => v
        Err(e) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e)
      }
      let bytes = match encode_message(report) {
        Some(v) => v
        None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
      }
      @v3.PluginResponse::{
        ..Default::default(),
        status: @v3.PluginStatus::PLUGIN_STATUS_OK,
        report: bytes,
      }
    }
    _ => error_response(@v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD, "unknown method: \{req.method_}")
  }
}
