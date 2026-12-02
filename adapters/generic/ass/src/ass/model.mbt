// ASS 布局模型与默认配置。

///| 文本宽度测量回调：一行文本、字号（px）、是否粗体 → 像素宽度。
pub type WidthMeasure = (String, UInt, Bool) -> Int

///| ASS 生成配置。
pub(all) struct AssOptions {
  play_res_x : Int
  play_res_y : Int
  font_name : String
  base_font_size : UInt
  scroll_time_ms : UInt
  fix_time_ms : UInt
  bottom_reserve_px : Int
  max_delay_ms : UInt
  width_scale : Double
  include_raw : Bool
  outline : UInt
  shadow : UInt
  bold : Bool
}

///|
pub fn AssOptions::default() -> Self {
  {
    play_res_x: 1920,
    play_res_y: 1080,
    font_name: "SimHei",
    base_font_size: 25U,
    scroll_time_ms: 8000U,
    fix_time_ms: 4000U,
    bottom_reserve_px: 60,
    max_delay_ms: 2000U,
    width_scale: 1.0,
    include_raw: true,
    outline: 2U,
    shadow: 0U,
    bold: false,
  }
}

///| 待布局的一条可见弹幕。
pub(all) struct AssItem {
  text : String
  placement : @v3.Placement
  size_px : UInt
  color_argb : UInt
  opacity : UInt
  bold : Bool
  position_ms : UInt
  order : Int
}

///| 布局结果：top/left 以 ASS 左上角（Alignment=7）为基准。
pub(all) struct AssLayoutItem {
  item : AssItem
  width : Int
  height : Int
  start_ms : UInt
  end_ms : UInt
  top : Int
  left : Int
  comment : Bool
}
