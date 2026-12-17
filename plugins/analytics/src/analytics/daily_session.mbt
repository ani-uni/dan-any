//! daily_heatmap 的可分片运行：按记录游标推进，跑完后补齐日期范围并生成报告。

///|
pub struct DailyRun {
  batch : @v3.DanmakuBundle
  filter : @v3.StatsFilter
  explicit_start : Int64?
  explicit_end : Int64?
  zone : @time.Zone
  zone_id : String
  records : Array[@v3.DanmakuRecord]
  counts : Map[Int64, UInt]
  mut min_day : Int64?
  mut max_day : Int64?
  mut missing_send_time : UInt
  mut invalid_send_time : UInt
  mut out_of_range : UInt
  filtered_out_count : UInt
  mut cursor : Int
  mut done : @v3.DailyHeatmapReport?
}

///|
pub fn DailyRun::new(
  batch : @v3.DanmakuBundle,
  config : @v3.DailyHeatmapConfig,
) -> Result[DailyRun, String] {
  let filter = filter_or_default(config.filter)
  match validate_filter(filter) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let explicit_start = match config.start_date {
    Some(s) => match parse_day(s) {
      Some(day) => Some(day)
      None => return Err("INVALID_DATE")
    }
    None => None
  }
  let explicit_end = match config.end_date {
    Some(s) => match parse_day(s) {
      Some(day) => Some(day)
      None => return Err("INVALID_DATE")
    }
    None => None
  }
  match (explicit_start, explicit_end) {
    (Some(a), Some(b)) => if a > b { return Err("INVALID_DATE_RANGE") }
    _ => ()
  }
  let (zone, zone_id) = resolve_zone()
  let (records, filtered_out_count) = filter_records(batch.records, filter)
  Ok({
    batch,
    filter,
    explicit_start,
    explicit_end,
    zone,
    zone_id,
    records,
    counts: Map([]),
    min_day: None,
    max_day: None,
    missing_send_time: 0U,
    invalid_send_time: 0U,
    out_of_range: 0U,
    filtered_out_count,
    cursor: 0,
    done: None,
  })
}

///|
pub fn DailyRun::step(
  self : DailyRun,
  budget : Int,
) -> Result[@v3.DailyHeatmapReport?, String] {
  let total = self.records.length()
  let limit = if budget <= 0 {
    total
  } else if self.cursor + budget > total {
    total
  } else {
    self.cursor + budget
  }
  let has_send_filter =
    self.filter.min_send_time_sec != None || self.filter.max_send_time_sec != None
  while self.cursor < limit {
    let record = self.records[self.cursor]
    self.cursor = self.cursor + 1
    @progress.report_advance()
    let no_time = match record.data {
      Some(data) => data.send_time == None
      None => true
    }
    if no_time {
      if !has_send_filter {
        self.missing_send_time += 1U
      }
      continue
    }
    match record_day(record, self.zone) {
      Some(day) => {
        let before_start = match self.explicit_start {
          Some(v) => day < v
          None => false
        }
        let after_end = match self.explicit_end {
          Some(v) => day > v
          None => false
        }
        if before_start || after_end {
          self.out_of_range += 1U
          continue
        }
        match self.counts.get(day) {
          Some(c) => self.counts[day] = c + 1U
          None => {
            self.counts[day] = 1U
            self.min_day = match self.min_day {
              Some(v) => Some(if day < v { day } else { v })
              None => Some(day)
            }
            self.max_day = match self.max_day {
              Some(v) => Some(if day > v { day } else { v })
              None => Some(day)
            }
          }
        }
      }
      None => self.invalid_send_time += 1U
    }
  }
  if self.cursor < total {
    return Ok(None)
  }
  if self.done is Some(_) {
    return Ok(self.done)
  }
  let input_count = self.batch.records.length().reinterpret_as_uint()
  let start_day = match self.explicit_start {
    Some(v) => v
    None => match self.min_day {
      Some(v) => v
      None => {
        let report : @v3.DailyHeatmapReport = {
          ..empty_daily_report(self.zone_id),
          input_count,
          filtered_out_count: self.filtered_out_count,
          skipped_no_send_time_count: self.missing_send_time,
          skipped_invalid_send_time_count: self.invalid_send_time,
          skipped_out_of_range_date_count: self.out_of_range,
        }
        self.done = Some(report)
        return Ok(Some(report))
      }
    }
  }
  let end_day = match self.explicit_end {
    Some(v) => v
    None => match self.max_day {
      Some(v) => v
      None => start_day
    }
  }
  if end_day < start_day {
    return Err("INVALID_DATE_RANGE")
  }
  let mut counted = 0U
  for day, count in self.counts {
    if day >= start_day && day <= end_day {
      counted += count
    }
  }
  let days : Array[@v3.DailyCount] = []
  let total_days = end_day - start_day + 1L
  let mut i = 0L
  while i < total_days {
    let day = start_day + i
    let count = match self.counts.get(day) {
      Some(v) => v
      None => 0U
    }
    days.push({ date: day_string(day), count })
    i += 1L
  }
  let report : @v3.DailyHeatmapReport = {
    days,
    input_count,
    filtered_out_count: self.filtered_out_count,
    counted_count: counted,
    skipped_no_send_time_count: self.missing_send_time,
    skipped_invalid_send_time_count: self.invalid_send_time,
    skipped_out_of_range_date_count: self.out_of_range,
    timezone_id: self.zone_id,
    start_date: day_string(start_day),
    end_date: day_string(end_day),
    algorithm_id: DAILY_ALGO_ID,
    algorithm_version: DAILY_ALGO_VERSION,
  }
  self.done = Some(report)
  Ok(Some(report))
}
