//! 可分片插件会话：把耗时的记录循环切成阶段，每片最多处理 budget 条记录。
//!
//! heatmap / find_peak 走完整阶段化（过滤 → 扫描 max_position → 分桶 → 生成报告）；
//! 其余方法目前一次完成（Done 立即返回），宿主仍能拿到边界快照，不谎报中间进度。

///|
pub struct HeatmapRun {
  batch : @v3.DanmakuBundle
  config : @v3.HeatmapConfig
  mut granularity : UInt
  max_buckets : UInt
  records : Array[@v3.DanmakuRecord]
  filtered_out_count : UInt
  /// 0 = 扫描 max_position；1 = 分桶；2 = 已完成
  mut stage : Int
  mut cursor : Int
  mut max_position : UInt
  mut missing_time : UInt
  mut duration : UInt
  mut buckets : Array[UInt]
  mut counted : UInt
  mut out_of_range : UInt
  mut report : @v3.HeatmapReport?
}

///|
pub fn HeatmapRun::new(
  batch : @v3.DanmakuBundle,
  config : @v3.HeatmapConfig,
) -> Result[HeatmapRun, String] {
  let max_buckets = match config.max_buckets {
    Some(v) => v
    None => DEFAULT_MAX_BUCKETS
  }
  match validate_filter(filter_or_default(config.filter)) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let (records, filtered_out_count) = filter_records(
    batch.records,
    filter_or_default(config.filter),
  )
  Ok({
    batch,
    config,
    // 0 表示待解析：stage 0 扫完 duration 后按 granularity_ms 决定。
    granularity: 0U,
    max_buckets,
    records,
    filtered_out_count,
    stage: 0,
    cursor: 0,
    max_position: 0U,
    missing_time: 0U,
    duration: 0U,
    buckets: [],
    counted: 0U,
    out_of_range: 0U,
    report: None,
  })
}

///|
pub fn HeatmapRun::step(
  self : HeatmapRun,
  budget : Int,
) -> Result[@v3.HeatmapReport?, String] {
  let total = self.records.length()
  let limit = @bounds.step_limit(self.cursor, total, budget)
  if self.stage == 0 {
    while self.cursor < limit {
      let record = self.records[self.cursor]
      self.cursor = self.cursor + 1
      @progress.report_advance()
      match record.data {
        Some(data) =>
          match data.time {
            Some(time) =>
              if time.position_ms > self.max_position {
                self.max_position = time.position_ms
              }
            None => self.missing_time += 1U
          }
        None => self.missing_time += 1U
      }
    }
    if self.cursor < total {
      return Ok(None)
    }
    // 扫描完成：决定 duration 并处理早退分支（与批量实现逐条对应）。
    let duration = match self.config.video_duration_ms {
      Some(v) => if v == 0U { return Err("INVALID_VIDEO_DURATION") } else { v }
      None => self.max_position
    }
    self.duration = duration
    self.granularity = resolve_granularity(
      self.config.granularity_ms,
      duration,
      self.config.target_buckets.unwrap_or(DEFAULT_TARGET_BUCKETS),
    )
    let input_count = self.batch.records.length().reinterpret_as_uint()
    if input_count == 0U {
      return Ok(Some(empty_heatmap_report(self.granularity, duration, 0U, 0U)))
    }
    if self.config.video_duration_ms is None && self.missing_time == input_count {
      return Ok(Some(
        empty_heatmap_report(self.granularity, duration, input_count, self.missing_time),
      ))
    }
    let bucket_count_64 = match
      @bounds.heatmap_bucket_count(
        duration.to_int64(),
        self.granularity.to_int64(),
        self.max_buckets.to_int64(),
      ) {
      Some(n) => n
      None => return Err("TOO_MANY_BUCKETS")
    }
    self.buckets = Array::make(bucket_count_64.to_int(), 0U)
    self.stage = 1
    self.cursor = 0
  }
  if self.stage == 1 {
    let stage1_limit = @bounds.step_limit(self.cursor, total, budget)
    let bucket_count_64 = self.buckets.length().to_int64()
    while self.cursor < stage1_limit {
      let record = self.records[self.cursor]
      self.cursor = self.cursor + 1
      match record.data {
        Some(data) =>
          match data.time {
            Some(time) =>
              if time.position_ms > self.duration {
                self.out_of_range += 1U
              } else {
                let index = @bounds.heatmap_bucket_index(
                  time.position_ms.to_int64(),
                  self.duration.to_int64(),
                  self.granularity.to_int64(),
                  bucket_count_64,
                ).to_int()
                self.buckets[index] += 1U
                self.counted += 1U
              }
            None => ()
          }
        None => ()
      }
    }
    if self.cursor < total {
      return Ok(None)
    }
    let points : Array[@v3.HeatmapPoint] = []
    for i in 0..<self.buckets.length() {
      points.push({
        time_ms: @bounds.heatmap_bucket_time_ms(
          i.to_int64(),
          self.duration.to_int64(),
          self.granularity.to_int64(),
          bucket_count_64,
        ).to_uint(),
        count: self.buckets[i],
      })
    }
    self.stage = 2
    self.report = Some({
      points,
      input_count: self.batch.records.length().reinterpret_as_uint(),
      counted_count: self.counted,
      skipped_missing_time_count: self.missing_time,
      skipped_out_of_range_count: self.out_of_range,
      granularity_ms: self.granularity,
      video_duration_ms: self.duration,
      algorithm_id: HEATMAP_ALGO_ID,
      algorithm_version: HEATMAP_ALGO_VERSION,
      filtered_out_count: self.filtered_out_count,
    })
  }
  Ok(self.report)
}


///|
pub struct ContentStatsRun {
  batch : @v3.DanmakuBundle
  top_n : UInt
  min_count : UInt
  records : Array[@v3.DanmakuRecord]
  counts : Map[String, UInt]
  order : Array[String]
  mut counted : UInt
  mut missing_content : UInt
  mut non_text : UInt
  mut empty_text : UInt
  filtered_out_count : UInt
  mut cursor : Int
  mut done : @v3.ContentStatsReport?
}

///|
pub fn ContentStatsRun::new(
  batch : @v3.DanmakuBundle,
  config : @v3.ContentStatsConfig,
) -> Result[ContentStatsRun, String] {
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
  match validate_filter(filter_or_default(config.filter)) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let (records, filtered_out_count) = filter_records(
    batch.records,
    filter_or_default(config.filter),
  )
  Ok({
    batch,
    top_n,
    min_count,
    records,
    counts: Map([]),
    order: [],
    counted: 0U,
    missing_content: 0U,
    non_text: 0U,
    empty_text: 0U,
    filtered_out_count,
    cursor: 0,
    done: None,
  })
}

///|
pub fn ContentStatsRun::step(
  self : ContentStatsRun,
  budget : Int,
) -> Result[@v3.ContentStatsReport?, String] {
  let total = self.records.length()
  let limit = @bounds.step_limit(self.cursor, total, budget)
  while self.cursor < limit {
    let record = self.records[self.cursor]
    self.cursor = self.cursor + 1
    @progress.report_advance()
    match record.data {
      Some(data) =>
        match data.content {
          Some(content) =>
            match content.body {
              @v3.DanmakuContent_Body::Text(text) =>
                if text.is_empty() {
                  self.empty_text += 1U
                } else {
                  self.counted += 1U
                  match self.counts.get(text) {
                    Some(c) => self.counts[text] = c + 1U
                    None => {
                      self.counts[text] = 1U
                      self.order.push(text)
                    }
                  }
                }
              @v3.DanmakuContent_Body::RichText(_) => self.non_text += 1U
              @v3.DanmakuContent_Body::Native(_) => self.non_text += 1U
              @v3.DanmakuContent_Body::NotSet => self.non_text += 1U
            }
          None => self.missing_content += 1U
        }
      None => self.missing_content += 1U
    }
  }
  if self.cursor < total {
    return Ok(None)
  }
  if self.done is None {
    let candidates : Array[(String, UInt, UInt)] = []
    for i in 0..<self.order.length() {
      let text = self.order[i]
      let count = match self.counts.get(text) {
        Some(c) => c
        None => 0U
      }
      if count >= self.min_count {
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
    let limit = @bounds.take_limit(self.top_n.to_int64(), candidates.length().to_int64()).to_int()
    for i in 0..<limit {
      items.push({ text: candidates[i].0, count: candidates[i].1 })
    }
    self.done = Some({
      items,
      input_count: self.batch.records.length().reinterpret_as_uint(),
      counted_count: self.counted,
      skipped_missing_content_count: self.missing_content,
      skipped_non_text_count: self.non_text,
      skipped_empty_count: self.empty_text,
      distinct_content_count: self.order.length().reinterpret_as_uint(),
      top_n: self.top_n,
      min_count: self.min_count,
      algorithm_id: CONTENT_STATS_ALGO_ID,
      algorithm_version: CONTENT_STATS_ALGO_VERSION,
      filtered_out_count: self.filtered_out_count,
    })
  }
  Ok(self.done)
}

///|
pub struct AnalyticsPluginSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
fn plugin_response_bytes(resp : @v3.PluginResponse) -> Bytes {
  match encode_message(resp) {
    Some(v) => v
    None => Bytes::make(0, b'\x00')
  }
}

///|
fn error_plugin_bytes(status : @v3.PluginStatus, message : String) -> Bytes {
  plugin_response_bytes(error_response(status, message))
}

///|
pub fn AnalyticsPluginSession::new(req : @v3.PluginRequest) -> AnalyticsPluginSession raise {
  if req.plugin_id != ANALYTICS_PLUGIN_ID {
    let bytes = error_plugin_bytes(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
    return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
  }
  let batch_res : Result[@v3.DanmakuBundle, Error] = try {
    Ok(@v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(req.payload)))
  } catch {
    e => Err(e)
  }
  let batch = match batch_res {
    Ok(v) => v
    Err(_) => {
      let bytes = error_plugin_bytes(
        @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
        "batch decode failed",
      )
      return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
    }
  }
  @progress.set_records_total(batch.records.length())
  match req.method_ {
    "heatmap" | "find_peak" => {
      let config_res : Result[@v3.HeatmapConfig, Error] = if req.config.length() == 0 {
        Ok(Default::default())
      } else {
        try {
          Ok(@v3.HeatmapConfig::read(@lib.BytesReader::from_bytes(req.config)))
        } catch {
          e => Err(e)
        }
      }
      let config = match config_res {
        Ok(v) => v
        Err(_) => {
          let bytes = error_plugin_bytes(
            @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
            "config decode failed",
          )
          return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
        }
      }
      let run = match HeatmapRun::new(batch, config) {
        Ok(v) => v
        Err(e) => {
          let bytes = error_plugin_bytes(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e)
          return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
        }
      }
      let find_peak_method = req.method_ == "find_peak"
      {
        step_fn: fn(budget) {
          match run.step(budget) {
            Err(e) =>
              @adapter_api.ExportStep::Done(
                error_plugin_bytes(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e),
              )
            Ok(None) => @adapter_api.ExportStep::Running(run.cursor, run.records.length())
            Ok(Some(report)) => {
              let resp : @v3.PluginResponse = if find_peak_method {
                let peak = match find_peak(report.points) {
                  Some(p) => p
                  None => {
                    return @adapter_api.ExportStep::Done(
                      error_plugin_bytes(
                        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
                        "report encode failed",
                      ),
                    )
                  }
                }
                {
                  ..Default::default(),
                  status: @v3.PluginStatus::PLUGIN_STATUS_OK,
                  report: (match encode_message(peak) {
                    Some(v) => v
                    None => Bytes::make(0, b'\x00')
                  }),
                }
              } else {
                {
                  ..Default::default(),
                  status: @v3.PluginStatus::PLUGIN_STATUS_OK,
                  report: (match encode_message(report) {
                    Some(v) => v
                    None => Bytes::make(0, b'\x00')
                  }),
                }
              }
              @adapter_api.ExportStep::Done(plugin_response_bytes(resp))
            }
          }
        },
      }
    }
    "content_stats" => {
      let config_res : Result[@v3.ContentStatsConfig, Error] = if req.config.length() == 0 {
        Ok(Default::default())
      } else {
        try {
          Ok(@v3.ContentStatsConfig::read(@lib.BytesReader::from_bytes(req.config)))
        } catch {
          e => Err(e)
        }
      }
      let config = match config_res {
        Ok(v) => v
        Err(_) => {
          let bytes = error_plugin_bytes(
            @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
            "config decode failed",
          )
          return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
        }
      }
      let run = match ContentStatsRun::new(batch, config) {
        Ok(v) => v
        Err(e) => {
          let bytes = error_plugin_bytes(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e)
          return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
        }
      }
      {
        step_fn: fn(budget) {
          match run.step(budget) {
            Err(e) =>
              @adapter_api.ExportStep::Done(
                error_plugin_bytes(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e),
              )
            Ok(None) => @adapter_api.ExportStep::Running(run.cursor, run.records.length())
            Ok(Some(report)) => {
              let resp : @v3.PluginResponse = {
                ..Default::default(),
                status: @v3.PluginStatus::PLUGIN_STATUS_OK,
                report: (match encode_message(report) {
                  Some(v) => v
                  None => Bytes::make(0, b'\x00')
                }),
              }
              @adapter_api.ExportStep::Done(plugin_response_bytes(resp))
            }
          }
        },
      }
    }
    "field_stats" => {
      let config_res : Result[@v3.FieldStatsConfig, Error] = if req.config.length() == 0 {
        Ok(Default::default())
      } else {
        try {
          Ok(@v3.FieldStatsConfig::read(@lib.BytesReader::from_bytes(req.config)))
        } catch {
          e => Err(e)
        }
      }
      let config = match config_res {
        Ok(v) => v
        Err(_) => {
          let bytes = error_plugin_bytes(
            @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
            "config decode failed",
          )
          return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
        }
      }
      let run = match FieldStatsRun::new(batch, config) {
        Ok(v) => v
        Err(e) => {
          let bytes = error_plugin_bytes(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e)
          return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
        }
      }
      {
        step_fn: fn(budget) {
          match run.step(budget) {
            Err(e) =>
              @adapter_api.ExportStep::Done(
                error_plugin_bytes(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e),
              )
            Ok(None) => @adapter_api.ExportStep::Running(run.cursor, run.records.length())
            Ok(Some(report)) => {
              let resp : @v3.PluginResponse = {
                ..Default::default(),
                status: @v3.PluginStatus::PLUGIN_STATUS_OK,
                report: (match encode_message(report) {
                  Some(v) => v
                  None => Bytes::make(0, b'\x00')
                }),
              }
              @adapter_api.ExportStep::Done(plugin_response_bytes(resp))
            }
          }
        },
      }
    }
    "daily_heatmap" => {
      let config_res : Result[@v3.DailyHeatmapConfig, Error] = if req.config.length() == 0 {
        Ok(Default::default())
      } else {
        try {
          Ok(@v3.DailyHeatmapConfig::read(@lib.BytesReader::from_bytes(req.config)))
        } catch {
          e => Err(e)
        }
      }
      let config = match config_res {
        Ok(v) => v
        Err(_) => {
          let bytes = error_plugin_bytes(
            @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
            "config decode failed",
          )
          return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
        }
      }
      let run = match DailyRun::new(batch, config) {
        Ok(v) => v
        Err(e) => {
          let bytes = error_plugin_bytes(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e)
          return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
        }
      }
      {
        step_fn: fn(budget) {
          match run.step(budget) {
            Err(e) =>
              @adapter_api.ExportStep::Done(
                error_plugin_bytes(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, e),
              )
            Ok(None) => @adapter_api.ExportStep::Running(run.cursor, run.records.length())
            Ok(Some(report)) => {
              let resp : @v3.PluginResponse = {
                ..Default::default(),
                status: @v3.PluginStatus::PLUGIN_STATUS_OK,
                report: (match encode_message(report) {
                  Some(v) => v
                  None => Bytes::make(0, b'\x00')
                }),
              }
              @adapter_api.ExportStep::Done(plugin_response_bytes(resp))
            }
          }
        },
      }
    }
    _ => {
      // 其余方法一次完成；边界快照仍然可用。
      let bytes = plugin_response_bytes(run_plugin(req))
      { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
    }
  }
}

///|
pub fn AnalyticsPluginSession::step(
  self : AnalyticsPluginSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}
