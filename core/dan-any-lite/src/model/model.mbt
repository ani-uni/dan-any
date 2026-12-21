pub const PLACEMENT_UNSPECIFIED : Int = 0

pub const PLACEMENT_SCROLL : Int = 1

pub const PLACEMENT_SCROLL_REVERSE : Int = 2

pub const PLACEMENT_TOP : Int = 3

pub const PLACEMENT_BOTTOM : Int = 4

pub const PLACEMENT_POSITIONED : Int = 5

pub const MODE_SCROLL : Int = 1

pub const MODE_BOTTOM : Int = 4

pub const MODE_TOP : Int = 5

pub const MODE_REVERSE : Int = 6

pub const COLOR_WHITE : UInt = 0xFFFFFFU

pub const DEFAULT_FONT_SIZE : Int = 25

pub(all) struct LiteRecord {
  id : String
  position_ms : UInt
  placement : Int
  color_rgb : UInt
  grad_end_rgb : Int
  like_count : Int
  font_size : Int
  opacity : Int
  send_time : Int64
  author : String
  text : String
}

pub fn LiteRecord::new(
  id~ : String = "",
  position_ms~ : UInt = 0U,
  placement~ : Int = MODE_SCROLL,
  color_rgb~ : UInt = COLOR_WHITE,
  grad_end_rgb~ : Int = -1,
  like_count~ : Int = -1,
  font_size~ : Int = DEFAULT_FONT_SIZE,
  opacity~ : Int = -1,
  send_time~ : Int64 = 0L,
  author~ : String = "",
  text~ : String = "",
) -> LiteRecord {
  {
    id,
    position_ms,
    placement,
    color_rgb,
    grad_end_rgb,
    like_count,
    font_size,
    opacity,
    send_time,
    author,
    text,
  }
}

pub(all) struct LiteExportOptions {
  bili_xml_legacy_p8 : Bool
  ddplay_emit_color_v2 : Bool
  ass_play_res_x : Int
  ass_play_res_y : Int
  ass_font_name : String
  ass_base_font_size : Int
  ass_bold : Bool
  ass_outline : Double
  ass_opacity : Int
  ass_bottom_reserve_px : Int
  ass_scroll_area : Double
  ass_scroll_time_ms : Int
  ass_fix_time_ms : Int
  ass_line_gap : Double
  ass_side_margin : Double
  ass_drop_overflow : Bool
}

pub fn LiteExportOptions::default() -> LiteExportOptions {
  {
    bili_xml_legacy_p8: false,
    ddplay_emit_color_v2: false,
    ass_play_res_x: 1920,
    ass_play_res_y: 1080,
    ass_font_name: "SimHei",
    ass_base_font_size: 25,
    ass_bold: false,
    ass_outline: 2.0,
    ass_opacity: 100,
    ass_bottom_reserve_px: 0,
    ass_scroll_area: 1.0,
    ass_scroll_time_ms: 8000,
    ass_fix_time_ms: 4000,
    ass_line_gap: 0.0,
    ass_side_margin: 0.0,
    ass_drop_overflow: false,
  }
}

pub fn placement_to_mode(placement : Int) -> Int {
  match placement {
    4 => MODE_BOTTOM
    3 => MODE_TOP
    2 => MODE_REVERSE
    _ => MODE_SCROLL
  }
}

pub fn bili_mode_to_lite_mode(mode : Int) -> Int {
  match mode {
    4 => MODE_BOTTOM
    5 => MODE_TOP
    6 => MODE_REVERSE
    _ => MODE_SCROLL
  }
}

pub fn lite_mode_to_placement_enum(mode : Int) -> Int {
  match mode {
    4 => PLACEMENT_BOTTOM
    5 => PLACEMENT_TOP
    6 => PLACEMENT_SCROLL_REVERSE
    _ => PLACEMENT_SCROLL
  }
}
