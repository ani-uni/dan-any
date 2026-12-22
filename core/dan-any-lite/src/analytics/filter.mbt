// Shared Lite record filter, mirroring plugins/analytics/src/analytics/filter.mbt.
// LiteRecord has no optional fields: position_ms always exists, send_time <= 0
// means "no send time", and placement uses the unified 1..4 enum.

///| Reject inverted ranges or placement codes outside 1..4.
pub fn validate_stats_filter(filter : LiteStatsFilter) -> Result[Unit, String] {
  match (filter.min_position_ms, filter.max_position_ms) {
    (Some(a), Some(b)) => if a > b {
      return Err("INVALID_FILTER")
    }
    _ => ()
  }
  match (filter.min_send_time_sec, filter.max_send_time_sec) {
    (Some(a), Some(b)) => if a > b {
      return Err("INVALID_FILTER")
    }
    _ => ()
  }
  for p in filter.placements {
    if p < 1 || p > 4 {
      return Err("INVALID_FILTER")
    }
  }
  Ok(())
}

fn passes_filter(record : @model.LiteRecord, filter : LiteStatsFilter) -> Bool {
  let pos_ok =
    (match filter.min_position_ms {
      Some(v) => record.position_ms >= v
      None => true
    }) &&
    (match filter.max_position_ms {
      Some(v) => record.position_ms <= v
      None => true
    })
  let send_ok = match (filter.min_send_time_sec, filter.max_send_time_sec) {
    (None, None) => true
    _ =>
      record.send_time > 0L &&
      (match filter.min_send_time_sec {
        Some(v) => record.send_time >= v
        None => true
      }) &&
      (match filter.max_send_time_sec {
        Some(v) => record.send_time <= v
        None => true
      })
  }
  let placement_ok = if filter.placements.length() == 0 {
    true
  } else {
    let mut found = false
    for p in filter.placements {
      if p == record.placement {
        found = true
      }
    }
    found
  }
  pos_ok && send_ok && placement_ok
}

fn filter_records(
  records : Array[@model.LiteRecord],
  filter : LiteStatsFilter,
) -> (Array[@model.LiteRecord], UInt) {
  let kept : Array[@model.LiteRecord] = []
  let mut dropped : UInt = 0U
  for record in records {
    if passes_filter(record, filter) {
      kept.push(record)
    } else {
      dropped += 1U
    }
  }
  (kept, dropped)
}

fn validate_options(opts : LiteAnalyticsOptions) -> Result[Unit, String] {
  match opts.parse_error {
    Some(e) => Err(e)
    None => validate_stats_filter(opts.filter)
  }
}

fn positive_or_default(value : UInt, error : String) -> Result[UInt, String] {
  if value == 0U { Err(error) } else { Ok(value) }
}
