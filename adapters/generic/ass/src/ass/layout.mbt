// 碰撞布局：几何候选 + 起播延迟；无可用位置时降级为 Comment（raw 仍保留原记录）。

priv struct Occupied {
  top : Int
  bottom : Int
  scroll : Bool
  tf : Int64
  td : Int64
}

///|
fn is_scroll(placement : @v3.Placement) -> Bool {
  match placement {
    @v3.Placement::PLACEMENT_SCROLL_LTR => true
    @v3.Placement::PLACEMENT_SCROLL_RTL => true
    @v3.Placement::PLACEMENT_UNSPECIFIED => true
    _ => false
  }
}

///|
fn vertical_overlap(top : Int, height : Int, occ : Occupied) -> Bool {
  top < occ.bottom && top + height > occ.top
}

///|
fn required_delay(
  desired : Int64,
  duration : Int64,
  width : Int,
  screen_width : Int,
  scroll : Bool,
  occ : Occupied,
) -> Int64 {
  if !scroll {
    return occ.td - desired
  }
  if !occ.scroll {
    return occ.td - desired
  }
  let denom = (screen_width + width).to_int64()
  let head_leave = screen_width.to_int64() * duration / denom
  let need_start = if occ.tf > occ.td - head_leave {
    occ.tf
  } else {
    occ.td - head_leave
  }
  need_start - desired
}

///|
fn better_candidate(
  current_delay : Int64?,
  current_top : Int,
  delay : Int64,
  top : Int,
  bottom_priority : Bool,
) -> Bool {
  match current_delay {
    None => true
    Some(best) =>
      if delay < best {
        true
      } else if delay > best {
        false
      } else if bottom_priority {
        top > current_top
      } else {
        top < current_top
      }
  }
}

///| 对一批弹幕做碰撞布局。
pub fn layout_items(
  items : Array[AssItem],
  options : AssOptions,
  measure : WidthMeasure?,
) -> Array[AssLayoutItem] {
  let sorted = items.copy()
  sorted.sort_by(fn(a, b) {
    if a.position_ms < b.position_ms {
      -1
    } else if a.position_ms > b.position_ms {
      1
    } else if a.order < b.order {
      -1
    } else if a.order > b.order {
      1
    } else {
      0
    }
  })
  let mut occupied : Array[Occupied] = []
  let result : Array[AssLayoutItem] = []
  let screen_width = options.play_res_x
  let screen_height = options.play_res_y
  let usable_height = screen_height - options.bottom_reserve_px
  let max_delay = options.max_delay_ms.to_int64()
  for item in sorted {
    let width =
      measure_text_width(measure, item.text, item.size_px, item.bold, options.width_scale) +
      options.outline.reinterpret_as_int() * 2
    let width = if width < 1 { 1 } else { width }
    let line_count = text_lines(item.text).length()
    let line_count = if line_count < 1 { 1 } else { line_count }
    let height = item.size_px.reinterpret_as_int() * line_count +
      options.outline.reinterpret_as_int() * 2
    let scroll = is_scroll(item.placement)
    let duration_ms = if scroll {
      options.scroll_time_ms
    } else {
      options.fix_time_ms
    }
    let duration = duration_ms.to_int64()
    let desired = item.position_ms.to_int64()
    // 已结束的占用不再影响布局
    let kept : Array[Occupied] = []
    for occ in occupied {
      if occ.td > desired {
        kept.push(occ)
      }
    }
    occupied = kept
    let bottom_priority = match item.placement {
      @v3.Placement::PLACEMENT_BOTTOM => true
      _ => false
    }
    let candidates : Array[Int] = []
    if bottom_priority {
      candidates.push(usable_height - height)
      for occ in occupied {
        candidates.push(occ.top - height)
      }
    } else {
      candidates.push(0)
      for occ in occupied {
        candidates.push(occ.bottom)
      }
    }
    let mut best_delay : Int64? = None
    let mut best_top = 0
    for top in candidates {
      if top < 0 || top + height > usable_height {
        continue
      }
      let mut delay : Int64 = 0L
      for occ in occupied {
        if vertical_overlap(top, height, occ) {
          let need = required_delay(desired, duration, width, screen_width, scroll, occ)
          if need > delay {
            delay = need
          }
        }
      }
      if delay < 0L {
        delay = 0L
      }
      if delay > max_delay {
        continue
      }
      if better_candidate(best_delay, best_top, delay, top, bottom_priority) {
        best_delay = Some(delay)
        best_top = top
      }
    }
    match best_delay {
      Some(delay) => {
        let start = desired + delay
        let end = start + duration
        let top = best_top
        let left = if scroll {
          0
        } else {
          let left = (screen_width - width) / 2
          if left < 0 { 0 } else { left }
        }
        result.push({
          item,
          width,
          height,
          start_ms: start.to_uint(),
          end_ms: end.to_uint(),
          top,
          left,
          comment: false,
        })
        let (tf, td) = if scroll {
          let denom = (screen_width + width).to_int64()
          (start + width.to_int64() * duration / denom, end)
        } else {
          (end, end)
        }
        occupied.push({
          top,
          bottom: top + height,
          scroll,
          tf,
          td,
        })
      }
      None =>
        result.push({
          item,
          width,
          height,
          start_ms: desired.to_uint(),
          end_ms: (desired + duration).to_uint(),
          top: 0,
          left: 0,
          comment: true,
        })
    }
  }
  result.sort_by(fn(a, b) {
    if a.start_ms < b.start_ms {
      -1
    } else if a.start_ms > b.start_ms {
      1
    } else if a.item.order < b.item.order {
      -1
    } else if a.item.order > b.item.order {
      1
    } else {
      0
    }
  })
  result
}
