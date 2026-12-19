// 碰撞布局：几何候选 + 起播延迟；无可用位置时降级为 Comment 或按配置丢弃。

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
fn vertical_overlap(top : Int, height : Int, gap : Int, occ : Occupied) -> Bool {
  top < occ.bottom + gap && top + height + gap > occ.top
}

///|
fn required_delay(
  desired : Int64,
  duration : Int64,
  width : Int,
  screen_width : Int,
  side_margin : Int,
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
  let travel = if screen_width > side_margin {
    (screen_width - side_margin).to_int64()
  } else {
    0L
  }
  let head_leave = travel * duration / denom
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

///|
fn prune_occupied(pool : Array[Occupied], desired : Int64) -> Array[Occupied] {
  let kept : Array[Occupied] = []
  for occ in pool {
    if occ.td > desired {
      kept.push(occ)
    }
  }
  kept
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
  let mut rtl_occupied : Array[Occupied] = []
  let mut ltr_occupied : Array[Occupied] = []
  let mut fixed_occupied : Array[Occupied] = []
  let result : Array[AssLayoutItem] = []
  let screen_width = options.play_res_x
  let screen_height = options.play_res_y
  let outline_pad = (non_negative(options.outline) * 2.0).round().to_int()
  let gap = non_negative(options.line_gap).round().to_int()
  let margin = non_negative(options.side_margin).round().to_int()
  let top_bound = gap
  let usable_height = screen_height - options.bottom_reserve_px - gap
  let scroll_area = clamp_scroll_area(options.scroll_area, 1.0)
  let scroll_usable_height = if scroll_area >= 1.0 {
    usable_height
  } else {
    let area_bottom = (screen_height.to_double() * scroll_area).round().to_int()
    if area_bottom < usable_height {
      area_bottom
    } else {
      usable_height
    }
  }
  let max_delay = options.max_delay_ms.to_int64()
  for item in sorted {
    let width =
      measure_text_width(measure, item.text, item.size_px, item.bold, options.width_scale) +
      outline_pad
    let width = if width < 1 { 1 } else { width }
    let line_count = text_lines(item.text).length()
    let line_count = if line_count < 1 { 1 } else { line_count }
    let height = item.size_px.reinterpret_as_int() * line_count + outline_pad
    let scroll = is_scroll(item.placement)
    let is_ltr = match item.placement {
      @v3.Placement::PLACEMENT_SCROLL_LTR => true
      _ => false
    }
    let duration_ms = if scroll {
      options.scroll_time_ms
    } else {
      options.fix_time_ms
    }
    let duration = duration_ms.to_int64()
    let desired = item.position_ms.to_int64()
    let occupied = if scroll {
      if is_ltr {
        ltr_occupied = prune_occupied(ltr_occupied, desired)
        ltr_occupied
      } else {
        rtl_occupied = prune_occupied(rtl_occupied, desired)
        rtl_occupied
      }
    } else {
      fixed_occupied = prune_occupied(fixed_occupied, desired)
      fixed_occupied
    }
    let bottom_priority = match item.placement {
      @v3.Placement::PLACEMENT_BOTTOM => true
      _ => false
    }
    let limit_bottom = if scroll { scroll_usable_height } else { usable_height }
    let candidates : Array[Int] = []
    if bottom_priority {
      candidates.push(limit_bottom - height)
      for occ in occupied {
        candidates.push(occ.top - gap - height)
      }
    } else {
      candidates.push(top_bound)
      for occ in occupied {
        candidates.push(occ.bottom + gap)
      }
    }
    let mut best_delay : Int64? = None
    let mut best_top = top_bound
    for top in candidates {
      if top < top_bound || top + height > limit_bottom {
        continue
      }
      let mut delay : Int64 = 0L
      for occ in occupied {
        if vertical_overlap(top, height, gap, occ) {
          let need = required_delay(
            desired,
            duration,
            width,
            screen_width,
            margin,
            scroll,
            occ,
          )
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
        let left = if scroll { 0 } else { screen_width / 2 }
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
          let tf_raw = start + (width + margin).to_int64() * duration / denom
          (if tf_raw > end { end } else { tf_raw }, end)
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
        if !options.drop_overflow {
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
