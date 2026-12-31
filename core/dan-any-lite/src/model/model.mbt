///|
pub const PLACEMENT_UNSPECIFIED : Int32 = 0

///|
pub const PLACEMENT_SCROLL_RTL : Int32 = 1

///|
pub const PLACEMENT_SCROLL_LTR : Int32 = 2

///|
pub const PLACEMENT_TOP : Int32 = 3

///|
pub const PLACEMENT_BOTTOM : Int32 = 4

///|
pub const PLACEMENT_SCROLL : Int32 = 1

///|
pub const PLACEMENT_SCROLL_REVERSE : Int32 = 2

///|
pub const PLACEMENT_POSITIONED : Int32 = 5

///|
pub const MODE_SCROLL : Int32 = 1

///|
pub const MODE_BOTTOM : Int32 = 4

///|
pub const MODE_TOP : Int32 = 5

///|
pub const MODE_REVERSE : Int32 = 6

///|
pub const COLOR_WHITE : UInt32 = 0xFFFFFFU

///|
pub const DEFAULT_FONT_SIZE : Int32 = 25

///|
pub const FLAG_HAS_GRADIENT : UInt32 = 1U

///|
pub const FLAG_DOWNGRADED : UInt32 = 2U

///|
pub const FLAG_PROTECTED : UInt32 = 4U

///|
pub const FLAG_FROM_LIVE : UInt32 = 8U

///|
pub const FLAG_LOSSY_REIMPORT : UInt32 = 16U

///|
pub const FLAG_BILI_NATIVE_MODE7 : UInt32 = 32U

///|
pub const FLAG_BILI_NATIVE_MODE8 : UInt32 = 64U

///|
pub const FLAG_BILI_NATIVE_MODE9 : UInt32 = 128U

///|
/// Preserve source native mode independently of projected placement.
pub fn bili_native_flags(mode : Int32) -> UInt32 {
  match mode {
    7 => FLAG_BILI_NATIVE_MODE7
    8 => FLAG_BILI_NATIVE_MODE8
    9 => FLAG_BILI_NATIVE_MODE9
    _ => 0U
  }
}

///|
pub(all) struct LiteRecord {
  id : String
  position_ms : UInt32
  placement : Int32
  color_rgb : UInt32
  grad_end_rgb : Int32
  like_count : Int32
  font_size : Int32
  opacity : Int32
  send_time : Int64
  author : String
  text : String
  source_tag : String
  flags : UInt32
}

///|
pub fn LiteRecord::new(
  id~ : String = "",
  position_ms~ : UInt32 = 0U,
  placement~ : Int32 = PLACEMENT_SCROLL_RTL,
  color_rgb~ : UInt32 = COLOR_WHITE,
  grad_end_rgb~ : Int32 = -1,
  like_count~ : Int32 = -1,
  font_size~ : Int32 = DEFAULT_FONT_SIZE,
  opacity~ : Int32 = -1,
  send_time~ : Int64 = 0L,
  author~ : String = "",
  text~ : String = "",
  source_tag~ : String = "",
  flags~ : UInt32 = 0U,
) -> LiteRecord {
  let effective_flags = if grad_end_rgb >= 0 {
    flags | FLAG_HAS_GRADIENT
  } else {
    flags & (0xFFFFFFFFU ^ FLAG_HAS_GRADIENT)
  }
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
    source_tag,
    flags: effective_flags,
  }
}

///|
pub(all) struct LiteExportOptions {
  bili_xml_legacy_p8 : Bool
  ddplay_emit_color_v2 : Bool
  ass_play_res_x : Int32
  ass_play_res_y : Int32
  ass_reference_height : Int32
  ass_font_name : String
  ass_base_font_size : Int32
  ass_bold : Bool
  ass_outline : Double
  ass_opacity : Int32
  ass_bottom_reserve_px : Int32
  ass_scroll_area : Double
  ass_top_area : Double
  ass_bottom_ignore_reserve : Bool
  ass_scroll_time_ms : Int32
  ass_fix_time_ms : Int32
  ass_line_gap : Double
  ass_side_margin : Double
  ass_drop_overflow : Bool
  lossy_marker : Bool
  embed_mode : String
}

///|
pub fn LiteExportOptions::default() -> LiteExportOptions {
  {
    bili_xml_legacy_p8: false,
    ddplay_emit_color_v2: false,
    ass_play_res_x: 1920,
    ass_play_res_y: 1080,
    ass_reference_height: 0,
    ass_font_name: "SimHei",
    ass_base_font_size: 25,
    ass_bold: false,
    ass_outline: 2.0,
    ass_opacity: 100,
    ass_bottom_reserve_px: 0,
    ass_scroll_area: 1.0,
    ass_top_area: 0.0,
    ass_bottom_ignore_reserve: false,
    ass_scroll_time_ms: 8000,
    ass_fix_time_ms: 4000,
    ass_line_gap: 0.0,
    ass_side_margin: 0.0,
    ass_drop_overflow: false,
    lossy_marker: true,
    embed_mode: "",
  }
}

///|
/// Standard placement → target Bilibili wire mode.
pub fn placement_to_mode(placement : Int32) -> Int32 {
  match placement {
    PLACEMENT_BOTTOM => MODE_BOTTOM
    PLACEMENT_TOP => MODE_TOP
    PLACEMENT_SCROLL_LTR => MODE_REVERSE
    _ => MODE_SCROLL
  }
}

///|
/// Bilibili wire mode → standard placement.
pub fn bili_mode_to_lite_mode(mode : Int32) -> Int32 {
  match mode {
    MODE_BOTTOM => PLACEMENT_BOTTOM
    MODE_TOP => PLACEMENT_TOP
    MODE_REVERSE => PLACEMENT_SCROLL_LTR
    _ => PLACEMENT_SCROLL_RTL
  }
}

///|
pub fn lite_mode_to_placement_enum(mode : Int32) -> Int32 {
  bili_mode_to_lite_mode(mode)
}
