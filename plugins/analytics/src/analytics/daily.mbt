// 每日弹幕热力：按 send_time 的本地日历日聚合，输出密集天数序列（含零计数天）。
// 日界由 env 注入的 TZIF_BYTES / TZ_OFFSET_SECONDS 决定；无注入时用宿主本地时区或 UTC。

const DAILY_ALGO_ID : String = "dan_any.plugin.analytics.daily-heatmap"

const DAILY_ALGO_VERSION : String = "1"

///| 解析 env 中的时区；返回 zone 与报告用的 id。
///| 优先级：TZIF_BYTES → TZ_OFFSET_SECONDS → 宿主 local_zone → UTC。
fn resolve_zone() -> (@time.Zone, String) {
  match @env.get_env("TZIF_BYTES") {
    Some(bytes) => {
      let id = match @env.get_env_string("TZIF_ID") {
        Some(v) => v
        None => "TZIF"
      }
      let r : Result[@time.Zone, Error] = try Ok(@time.Zone::from_tzif(id, bytes)) catch {
        e => Err(e)
      }
      match r {
        Ok(zone) => return (zone, id)
        Err(_) => ()
      }
    }
    None => ()
  }
  match @env.get_env_string("TZ_OFFSET_SECONDS") {
    Some(s) => match @json_ext.parse_int64_str(s) {
      Some(sec) => {
        let id = match @env.get_env_string("TZ") {
          Some(v) if v != "" => v
          _ => "UTC+offset"
        }
        let r : Result[@time.Zone, Error] = try Ok(@time.fixed_zone(id, sec.to_int())) catch {
          e => Err(e)
        }
        match r {
          Ok(zone) => return (zone, id)
          Err(_) => ()
        }
      }
      None => ()
    }
    None => ()
  }
  let r : Result[@time.Zone, Error] = try Ok(@time.local_zone()) catch { e => Err(e) }
  match r {
    Ok(zone) => (zone, zone.to_string())
    Err(_) => (@time.utc_zone, "UTC")
  }
}

///| 解析 YYYY-MM-DD 为 unix_day；非法返回 None。
fn parse_day(s : String) -> Int64? {
  let r : Result[@time.PlainDate, Error] = try Ok(@string.FromStr::from_str(s)) catch {
    e => Err(e)
  }
  match r {
    Ok(d) => Some(d.to_unix_day())
    Err(_) => None
  }
}

fn day_string(day : Int64) -> String {
  let r : Result[@time.PlainDate, Error] = try Ok(@time.PlainDate::from_unix_day(day)) catch {
    e => Err(e)
  }
  match r {
    Ok(d) => d.to_string()
    Err(_) => ""
  }
}

fn empty_daily_report(zone_id : String) -> @v3.DailyHeatmapReport {
  {
    days: [],
    input_count: 0U,
    filtered_out_count: 0U,
    counted_count: 0U,
    skipped_no_send_time_count: 0U,
    skipped_invalid_send_time_count: 0U,
    skipped_out_of_range_date_count: 0U,
    timezone_id: zone_id,
    start_date: "",
    end_date: "",
    algorithm_id: DAILY_ALGO_ID,
    algorithm_version: DAILY_ALGO_VERSION,
  }
}

///| 单条记录归日：无 send_time / 时间超界返回 None。
fn record_day(record : @v3.DanmakuRecord, zone : @time.Zone) -> Int64? {
  match record.data {
    Some(data) => match data.send_time {
      Some(ts) => {
        let r : Result[@time.ZonedDateTime, Error] = try Ok(
          @time.ZonedDateTime::from_unix_second(ts.seconds, nanosecond=ts.nanos, zone=zone),
        ) catch { e => Err(e) }
        match r {
          Ok(dt) => Some(dt.to_plain_date().to_unix_day())
          Err(_) => None
        }
      }
      None => None
    }
    None => None
  }
}

///| 按本地日历日聚合 send_time；输出范围内每一天一条，含 count=0。
///| start_date/end_date 显式给定时闭区间；缺省端取有效记录的最小/最大日。
pub fn compute_daily_heatmap(
  batch : @v3.DanmakuBundle,
  config : @v3.DailyHeatmapConfig,
) -> Result[@v3.DailyHeatmapReport, String] {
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
  let input_count = batch.records.length().reinterpret_as_uint()
  if input_count == 0U {
    return Ok(empty_daily_report(zone_id))
  }
  let (records, filtered_out_count) = filter_records(batch.records, filter)
  let counts : Map[Int64, UInt] = Map([])
  let mut min_day : Int64? = None
  let mut max_day : Int64? = None
  let mut missing_send_time = 0U
  let mut invalid_send_time = 0U
  let mut out_of_range = 0U
  let has_send_filter =
    filter.min_send_time_sec != None || filter.max_send_time_sec != None
  for record in records {
    let no_time = match record.data {
      Some(data) => data.send_time == None
      None => true
    }
    if no_time {
      if !has_send_filter {
        missing_send_time += 1U
      }
      continue
    }
    match record_day(record, zone) {
      Some(day) => {
        let before_start = match explicit_start {
          Some(v) => day < v
          None => false
        }
        let after_end = match explicit_end {
          Some(v) => day > v
          None => false
        }
        if before_start || after_end {
          out_of_range += 1U
          continue
        }
        match counts.get(day) {
          Some(c) => counts[day] = c + 1U
          None => {
            counts[day] = 1U
            min_day = match min_day {
              Some(v) => Some(if day < v { day } else { v })
              None => Some(day)
            }
            max_day = match max_day {
              Some(v) => Some(if day > v { day } else { v })
              None => Some(day)
            }
          }
        }
      }
      None => invalid_send_time += 1U
    }
  }
  let start_day = match explicit_start {
    Some(v) => v
    None => match min_day {
      Some(v) => v
      None => return Ok({
        ..empty_daily_report(zone_id),
        input_count,
        filtered_out_count,
        skipped_no_send_time_count: missing_send_time,
        skipped_invalid_send_time_count: invalid_send_time,
        skipped_out_of_range_date_count: out_of_range,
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
  let mut counted = 0U
  for (day, count) in counts {
    if day >= start_day && day <= end_day {
      counted += count
    }
  }
  let days : Array[@v3.DailyCount] = []
  let total = end_day - start_day + 1L
  let mut i = 0L
  while i < total {
    let day = start_day + i
    let count = match counts.get(day) {
      Some(v) => v
      None => 0U
    }
    days.push({ date: day_string(day), count })
    i += 1L
  }
  @progress.report_current(records.length(), records.length())
  Ok({
    days,
    input_count,
    filtered_out_count,
    counted_count: counted,
    skipped_no_send_time_count: missing_send_time,
    skipped_invalid_send_time_count: invalid_send_time,
    skipped_out_of_range_date_count: out_of_range,
    timezone_id: zone_id,
    start_date: day_string(start_day),
    end_date: day_string(end_day),
    algorithm_id: DAILY_ALGO_ID,
    algorithm_version: DAILY_ALGO_VERSION,
  })
}
