// 统计插件统一输入过滤：所有 compute_* 与流式累加器共用。
// 缺字段的记录：对应范围未指定时通过，指定时不通过；placement 未指定时通过。

fn in_position(record : @v3.DanmakuRecord, filter : @v3.StatsFilter) -> Bool {
  match record.data {
    Some(data) => match data.time {
      Some(time) =>
        (match filter.min_position_ms {
          Some(v) => time.position_ms >= v
          None => true
        }) && (match filter.max_position_ms {
          Some(v) => time.position_ms <= v
          None => true
        })
      None => filter.min_position_ms == None && filter.max_position_ms == None
    }
    None => filter.min_position_ms == None && filter.max_position_ms == None
  }
}

fn in_send_time(record : @v3.DanmakuRecord, filter : @v3.StatsFilter) -> Bool {
  match record.data {
    Some(data) => match data.send_time {
      Some(ts) =>
        (match filter.min_send_time_sec {
          Some(v) => ts.seconds >= v
          None => true
        }) && (match filter.max_send_time_sec {
          Some(v) => ts.seconds <= v
          None => true
        })
      None => filter.min_send_time_sec == None && filter.max_send_time_sec == None
    }
    None => filter.min_send_time_sec == None && filter.max_send_time_sec == None
  }
}

fn in_placement(record : @v3.DanmakuRecord, filter : @v3.StatsFilter) -> Bool {
  if filter.placements.length() == 0 {
    return true
  }
  match record.data {
    Some(data) => match data.appearance {
      Some(app) => {
        let code = app.placement.to_enum().0
        for p in filter.placements {
          if p.to_enum().0 == code {
            return true
          }
        }
        false
      }
      None => false
    }
    None => false
  }
}

pub fn passes_filter(record : @v3.DanmakuRecord, filter : @v3.StatsFilter) -> Bool {
  in_position(record, filter) && in_send_time(record, filter) && in_placement(record, filter)
}

///| 过滤数组；返回保留记录与被排除条数。
pub fn filter_records(
  records : Array[@v3.DanmakuRecord],
  filter : @v3.StatsFilter,
) -> (Array[@v3.DanmakuRecord], UInt) {
  let kept : Array[@v3.DanmakuRecord] = []
  let mut dropped = 0U
  for record in records {
    if passes_filter(record, filter) {
      kept.push(record)
    } else {
      dropped += 1U
    }
  }
  (kept, dropped)
}

///| 非法配置：范围倒置或 placements 含 UNSPECIFIED → Err("INVALID_FILTER")。
pub fn validate_filter(filter : @v3.StatsFilter) -> Result[Unit, String] {
  match (filter.min_position_ms, filter.max_position_ms) {
    (Some(a), Some(b)) => if a > b { return Err("INVALID_FILTER") }
    _ => ()
  }
  match (filter.min_send_time_sec, filter.max_send_time_sec) {
    (Some(a), Some(b)) => if a > b { return Err("INVALID_FILTER") }
    _ => ()
  }
  for p in filter.placements {
    if p == @v3.Placement::PLACEMENT_UNSPECIFIED {
      return Err("INVALID_FILTER")
    }
  }
  Ok(())
}

///| Config.filter 是 proto message（可空）；空值等价空过滤。
pub fn filter_or_default(value : @v3.StatsFilter?) -> @v3.StatsFilter {
  match value {
    Some(f) => f
    None => Default::default()
  }
}
