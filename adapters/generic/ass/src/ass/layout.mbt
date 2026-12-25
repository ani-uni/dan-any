// 碰撞布局：几何候选 + 起播延迟；无可用位置时降级为 Comment 或按配置丢弃。

priv struct Occupied {
  top : Int
  bottom : Int
  scroll : Bool
  mut tf : Int64
  mut td : Int64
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
fn required_delay_fast(
  desired : Int64,
  head_leave : Int64,
  scroll : Bool,
  occ : Occupied,
) -> Int64 {
  if !scroll || !occ.scroll {
    return occ.td - desired
  }
  let need_start = if occ.tf > occ.td - head_leave {
    occ.tf
  } else {
    occ.td - head_leave
  }
  need_start - desired
}

///|
fn prune_occupied_in_place(pool : Array[Occupied], desired : Int64) -> Unit {
  let mut w = 0
  let len = pool.length()
  for i = 0; i < len; i = i + 1 {
    if pool[i].td > desired {
      if w != i {
        pool[w] = pool[i]
      }
      w = w + 1
    }
  }
  while pool.length() > w {
    ignore(pool.pop())
  }
}

///| 同 (top, bottom, scroll) 轨道合并为单一 max(tf)/max(td)（与全量比较数学等价）。
fn merge_occupied(
  pool : Array[Occupied],
  top : Int,
  bottom : Int,
  scroll : Bool,
  tf : Int64,
  td : Int64,
) -> Unit {
  for occ in pool {
    if occ.top == top && occ.bottom == bottom && occ.scroll == scroll {
      if tf > occ.tf { occ.tf = tf }
      if td > occ.td { occ.td = td }
      return
    }
  }
  pool.push({ top, bottom, scroll, tf, td })
}

///| 对一批弹幕做碰撞布局。
pub fn layout_items(
  items : Array[AssItem],
  options : AssOptions,
  measure : WidthMeasure?,
) -> Array[AssLayoutItem] {
  let options = resolve_ass_options(options)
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
  let rtl_occupied : Array[Occupied] = []
  let ltr_occupied : Array[Occupied] = []
  let fixed_occupied : Array[Occupied] = []
  let candidates : Array[Int] = []
  let result : Array[AssLayoutItem] = []
  let screen_width = options.play_res_x
  let screen_height = options.play_res_y
  let outline_pad = (non_negative(options.outline) * 2.0).round().to_int()
  let gap = non_negative(options.line_gap).round().to_int()
  let margin = non_negative(options.side_margin).round().to_int()
  let travel = if screen_width > margin {
    (screen_width - margin).to_int64()
  } else {
    0L
  }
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
  let top_area = match options.top_area {
    Some(v) => clamp_scroll_area(v, scroll_area)
    None => scroll_area
  }
  let top_usable_height = if top_area >= 1.0 {
    usable_height
  } else {
    let area_bottom = (screen_height.to_double() * top_area).round().to_int()
    if area_bottom < usable_height {
      area_bottom
    } else {
      usable_height
    }
  }
  let bottom_limit = if options.bottom_ignore_reserve {
    screen_height
  } else {
    screen_height - options.bottom_reserve_px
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
    let head_leave = if scroll {
      travel * duration / (screen_width + width).to_int64()
    } else {
      0L
    }
    let occupied = if scroll {
      if is_ltr {
        prune_occupied_in_place(ltr_occupied, desired)
        ltr_occupied
      } else {
        prune_occupied_in_place(rtl_occupied, desired)
        rtl_occupied
      }
    } else {
      prune_occupied_in_place(fixed_occupied, desired)
      fixed_occupied
    }
    let bottom_priority = match item.placement {
      @v3.Placement::PLACEMENT_BOTTOM => true
      _ => false
    }
    let limit_bottom = if scroll {
      scroll_usable_height
    } else if bottom_priority {
      bottom_limit
    } else {
      top_usable_height
    }
    candidates.clear()
    if bottom_priority {
      let c0 = limit_bottom - height
      if c0 >= top_bound && c0 + height <= limit_bottom {
        candidates.push(c0)
      }
      for occ in occupied {
        let c = occ.top - gap - height
        if c >= top_bound && c + height <= limit_bottom {
          candidates.push(c)
        }
      }
      candidates.sort_by(fn(a, b) { if a > b { -1 } else if a < b { 1 } else { 0 } })
    } else {
      if top_bound + height <= limit_bottom {
        candidates.push(top_bound)
      }
      for occ in occupied {
        let c = occ.bottom + gap
        if c >= top_bound && c + height <= limit_bottom {
          candidates.push(c)
        }
      }
      candidates.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
    }
    let mut best_delay : Int64? = None
    let mut best_top = top_bound
    let mut prev_top = -2147483648
    for top in candidates {
      if top == prev_top {
        continue
      }
      prev_top = top
      let delay_limit = match best_delay {
        Some(b) => if b < max_delay { b } else { max_delay }
        None => max_delay
      }
      let mut delay : Int64 = 0L
      let mut pruned = false
      for occ in occupied {
        if vertical_overlap(top, height, gap, occ) {
          let need = required_delay_fast(desired, head_leave, scroll, occ)
          if need > delay {
            delay = need
            if delay > delay_limit {
              pruned = true
              break
            }
          }
        }
      }
      if pruned {
        continue
      }
      // candidates 已按空间优先序排好：相等 delay 时先遇到的严格更优，delay==0 直接命中全局最优
      let is_better = match best_delay {
        None => true
        Some(b) => delay < b
      }
      if is_better {
        best_delay = Some(delay)
        best_top = top
        if delay == 0L {
          break
        }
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
        merge_occupied(occupied, top, top + height, scroll, tf, td)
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
