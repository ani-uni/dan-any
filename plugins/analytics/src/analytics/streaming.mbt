// analytics 流式累加器：逐条弹幕更新统计状态，结束时生成报告。
// 内存 O(bucket 数 + distinct 词数)，与输入记录数无关（统计结果本身除外）。

///| 热力图流式累加器：调用方必须提供 duration（批量版会预扫描 max_position）。
///| max_position 仅作记账，不用于推断 duration。
pub struct HeatmapStream {
  granularity : UInt
  duration : UInt
  max_buckets : UInt
  buckets : Array[UInt]
  mut input_count : UInt
  mut counted : UInt
  mut missing_time : UInt
  mut out_of_range : UInt
  mut max_position : UInt
  filter : @v3.StatsFilter
  mut filtered_out : UInt
}

pub fn HeatmapStream::new(
  granularity : UInt,
  duration : UInt,
  max_buckets : UInt,
  filter~ : @v3.StatsFilter = Default::default(),
  target_buckets~ : UInt = DEFAULT_TARGET_BUCKETS,
) -> Result[Self, String] {
  // 0 = 自动粒度：按调用方提供的 duration 选桶数（流式路径无法预扫描 max_position）。
  let resolved = if granularity == 0U {
    resolve_granularity(Some(0U), duration, target_buckets)
  } else {
    granularity
  }
  let n64 = match
    @bounds.heatmap_bucket_count(
      duration.to_int64(),
      resolved.to_int64(),
      max_buckets.to_int64(),
    ) {
    Some(n) => n
    None => return Err("TOO_MANY_BUCKETS")
  }
  let n = n64.to_int()
  Ok({ granularity: resolved, duration, max_buckets, buckets: Array::make(n, 0U), input_count: 0U, counted: 0U, missing_time: 0U, out_of_range: 0U, max_position: 0U, filter, filtered_out: 0U })
}

pub fn HeatmapStream::consume(self : HeatmapStream, record : @v3.DanmakuRecord) -> Unit {
  if !passes_filter(record, self.filter) {
    self.filtered_out += 1U
    return
  }
  self.input_count += 1U
  match record.data {
    Some(data) =>
      match data.time {
        Some(time) => {
          if time.position_ms > self.max_position {
            self.max_position = time.position_ms
          }
          if time.position_ms > self.duration {
            self.out_of_range += 1U
          } else {
            let idx = @bounds.heatmap_bucket_index(
              time.position_ms.to_int64(),
              self.duration.to_int64(),
              self.granularity.to_int64(),
              self.buckets.length().to_int64(),
            ).to_int()
            if idx < self.buckets.length() {
              self.buckets[idx] += 1U
              self.counted += 1U
            } else {
              self.out_of_range += 1U
            }
          }
        }
        None => self.missing_time += 1U
      }
    None => self.missing_time += 1U
  }
}

pub fn HeatmapStream::finish(self : HeatmapStream) -> @v3.HeatmapReport {
  let points : Array[@v3.HeatmapPoint] = []
  let bucket_count_64 = self.buckets.length().to_int64()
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
  {
    points,
    input_count: self.input_count,
    counted_count: self.counted,
    skipped_missing_time_count: self.missing_time,
    skipped_out_of_range_count: self.out_of_range,
    granularity_ms: self.granularity,
    video_duration_ms: self.duration,
    algorithm_id: HEATMAP_ALGO_ID,
    algorithm_version: HEATMAP_ALGO_VERSION,
    filtered_out_count: self.filtered_out,
  }
}

///| 内容统计流式累加器：O(distinct 文本数)。
pub struct ContentStatsStream {
  top_n : UInt
  min_count : UInt
  counts : Map[String, UInt]
  order : Array[String]
  mut input_count : UInt
  mut counted : UInt
  mut missing_content : UInt
  mut non_text : UInt
  mut empty_text : UInt
  filter : @v3.StatsFilter
  mut filtered_out : UInt
}

pub fn ContentStatsStream::new(
  top_n : UInt,
  min_count : UInt,
  filter~ : @v3.StatsFilter = Default::default(),
) -> Self {
  { top_n, min_count, counts: Map([]), order: [], input_count: 0U, counted: 0U, missing_content: 0U, non_text: 0U, empty_text: 0U, filter, filtered_out: 0U }
}

pub fn ContentStatsStream::consume(self : ContentStatsStream, record : @v3.DanmakuRecord) -> Unit {
  if !passes_filter(record, self.filter) {
    self.filtered_out += 1U
    return
  }
  self.input_count += 1U
  match record.data {
    Some(data) =>
      match data.content {
        Some(content) =>
          match content.body {
            @v3.DanmakuContent_Body::Text(text) => {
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
            }
            _ => self.non_text += 1U
          }
        None => self.missing_content += 1U
      }
    None => self.missing_content += 1U
  }
}

pub fn ContentStatsStream::finish(self : ContentStatsStream) -> @v3.ContentStatsReport {
  // 与批量版采用同样的 top_items 语义：按 count 降序、并列按首次出现。
  let items : Array[(String, UInt)] = []
  for text in self.order {
    match self.counts.get(text) {
      Some(c) => if c >= self.min_count { items.push((text, c)) }
      None => ()
    }
  }
  items.sort_by(fn(a, b) {
    if a.1 > b.1 { -1 } else if a.1 < b.1 { 1 } else { 0 } // 稳定排序保留首次出现顺序
  })
  let out : Array[@v3.ContentCount] = []
  let n = @bounds.take_limit(self.top_n.to_int64(), items.length().to_int64()).to_int()
  for i in 0..<n {
    out.push({ text: items[i].0, count: items[i].1 })
  }
  {
    items: out,
    input_count: self.input_count,
    counted_count: self.counted,
    skipped_missing_content_count: self.missing_content,
    skipped_non_text_count: self.non_text,
    skipped_empty_count: self.empty_text,
    distinct_content_count: self.counts.length().reinterpret_as_uint(),
    top_n: self.top_n,
    min_count: self.min_count,
    algorithm_id: CONTENT_STATS_ALGO_ID,
    algorithm_version: CONTENT_STATS_ALGO_VERSION,
    filtered_out_count: self.filtered_out,
  }
}

///| 每日热力流式累加器：逐条记录按 send_time 的本地日累加。
///| 采用与批量版相同的 env 时区解析、过滤和密集输出语义。
pub struct DailyHeatmapStream {
  zone : @time.Zone
  zone_id : String
  filter : @v3.StatsFilter
  counts : Map[Int64, UInt]
  mut input_count : UInt
  mut filtered_out : UInt
  mut counted : UInt
  mut missing_send_time : UInt
  mut invalid_send_time : UInt
  out_of_range : UInt
}

pub fn DailyHeatmapStream::new(filter~ : @v3.StatsFilter = Default::default()) -> Self {
  let (zone, zone_id) = resolve_zone()
  {
    zone,
    zone_id,
    filter,
    counts: Map([]),
    input_count: 0U,
    filtered_out: 0U,
    counted: 0U,
    missing_send_time: 0U,
    invalid_send_time: 0U,
    out_of_range: 0U,
  }
}

pub fn DailyHeatmapStream::consume(self : DailyHeatmapStream, record : @v3.DanmakuRecord) -> Unit {
  self.input_count += 1U
  if !passes_filter(record, self.filter) {
    self.filtered_out += 1U
    return
  }
  let no_time = match record.data {
    Some(data) => data.send_time == None
    None => true
  }
  if no_time {
    self.missing_send_time += 1U
    return
  }
  match record_day(record, self.zone) {
    Some(day) => {
      match self.counts.get(day) {
        Some(c) => self.counts[day] = c + 1U
        None => self.counts[day] = 1U
      }
      self.counted += 1U
    }
    None => self.invalid_send_time += 1U
  }
}

///| finish：按显式日期范围或有效记录范围输出密集 days[]。
pub fn DailyHeatmapStream::finish(
  self : DailyHeatmapStream,
  start_date~ : String? = None,
  end_date~ : String? = None,
) -> Result[@v3.DailyHeatmapReport, String] {
  let explicit_start = match start_date {
    Some(s) => match parse_day(s) {
      Some(day) => Some(day)
      None => return Err("INVALID_DATE")
    }
    None => None
  }
  let explicit_end = match end_date {
    Some(s) => match parse_day(s) {
      Some(day) => Some(day)
      None => return Err("INVALID_DATE")
    }
    None => None
  }
  let mut min_day : Int64? = None
  let mut max_day : Int64? = None
  for (day, _) in self.counts {
    min_day = match min_day {
      Some(v) => Some(if day < v { day } else { v })
      None => Some(day)
    }
    max_day = match max_day {
      Some(v) => Some(if day > v { day } else { v })
      None => Some(day)
    }
  }
  let start_day = match explicit_start {
    Some(v) => v
    None => match min_day {
      Some(v) => v
      None => return Ok({
        days: [],
        input_count: self.input_count,
        filtered_out_count: self.filtered_out,
        counted_count: 0U,
        skipped_no_send_time_count: self.missing_send_time,
        skipped_invalid_send_time_count: self.invalid_send_time,
        skipped_out_of_range_date_count: 0U,
        timezone_id: self.zone_id,
        start_date: "",
        end_date: "",
        algorithm_id: DAILY_ALGO_ID,
        algorithm_version: DAILY_ALGO_VERSION,
      })
    }
  }
  let end_day = match explicit_end {
    Some(v) => v
    None => match max_day {
      Some(v) => v
      None => start_day
    }
  }
  if end_day < start_day {
    return Err("INVALID_DATE_RANGE")
  }
  let days : Array[@v3.DailyCount] = []
  let mut counted = 0U
  let mut out_of_range = 0U
  let total = end_day - start_day + 1L
  let mut i = 0L
  while i < total {
    let day = start_day + i
    let count = match self.counts.get(day) {
      Some(v) => v
      None => 0U
    }
    days.push({ date: day_string(day), count })
    counted += count
    i += 1L
  }
  for (day, count) in self.counts {
    if day < start_day || day > end_day {
      out_of_range += count
    }
  }
  Ok({
    days,
    input_count: self.input_count,
    filtered_out_count: self.filtered_out,
    counted_count: counted,
    skipped_no_send_time_count: self.missing_send_time,
    skipped_invalid_send_time_count: self.invalid_send_time,
    skipped_out_of_range_date_count: out_of_range,
    timezone_id: self.zone_id,
    start_date: day_string(start_day),
    end_date: day_string(end_day),
    algorithm_id: DAILY_ALGO_ID,
    algorithm_version: DAILY_ALGO_VERSION,
  })
}
