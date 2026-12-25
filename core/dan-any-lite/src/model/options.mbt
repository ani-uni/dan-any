///|
pub fn parse_export_options(bytes : Bytes) -> LiteExportOptions {
  let base = LiteExportOptions::default()
  let n = bytes.length()
  if n == 0 {
    return base
  }
  let mut bili_xml_legacy_p8 = base.bili_xml_legacy_p8
  let mut ddplay_emit_color_v2 = base.ddplay_emit_color_v2
  let mut ass_play_res_x = base.ass_play_res_x
  let mut ass_play_res_y = base.ass_play_res_y
  let mut ass_reference_height = base.ass_reference_height
  let mut ass_font_name = base.ass_font_name
  let mut ass_base_font_size = base.ass_base_font_size
  let mut ass_bold = base.ass_bold
  let mut ass_outline = base.ass_outline
  let mut ass_opacity = base.ass_opacity
  let mut ass_bottom_reserve_px = base.ass_bottom_reserve_px
  let mut ass_scroll_area = base.ass_scroll_area
  let mut ass_top_area = base.ass_top_area
  let mut ass_bottom_ignore_reserve = base.ass_bottom_ignore_reserve
  let mut ass_scroll_time_ms = base.ass_scroll_time_ms
  let mut ass_fix_time_ms = base.ass_fix_time_ms
  let mut ass_line_gap = base.ass_line_gap
  let mut ass_side_margin = base.ass_side_margin
  let mut ass_drop_overflow = base.ass_drop_overflow
  let mut lossy_marker = base.lossy_marker
  let mut embed_mode = base.embed_mode
  let mut has_embed_mode = false

  let mut ls = 0
  for i in 0..<=n {
    if i == n || bytes[i] == b'\n' {
      let mut le = i
      if le > ls && bytes[le - 1] == b'\r' {
        le -= 1
      }
      if le > ls {
        let mut eq = -1
        for k in ls..<le {
          if bytes[k] == b'=' {
            eq = k
            break
          }
        }
        if eq > ls {
          let key = decode_utf8_lossy(bytes, ls, eq)
          let val_s = eq + 1
          let val = decode_utf8_lossy(bytes, val_s, le)
          match key {
            "bili_xml_legacy_p8" =>
              bili_xml_legacy_p8 = val == "1" || val == "true"
            "ddplay_emit_color_v2" =>
              ddplay_emit_color_v2 = val == "1" || val == "true"
            "ass_play_res_x" =>
              ass_play_res_x = parse_i64_bytes(bytes, val_s, le).to_int()
            "ass_play_res_y" =>
              ass_play_res_y = parse_i64_bytes(bytes, val_s, le).to_int()
            "ass_reference_height" | "reference_height" =>
              ass_reference_height = parse_i64_bytes(bytes, val_s, le).to_int()
            "ass_font_name" => if val.length() > 0 { ass_font_name = val }
            "ass_base_font_size" =>
              ass_base_font_size = parse_i64_bytes(bytes, val_s, le).to_int()
            "ass_bold" => ass_bold = val == "1" || val == "true"
            "ass_outline" => ass_outline = parse_f64_bytes(bytes, val_s, le)
            "ass_opacity" =>
              ass_opacity = parse_i64_bytes(bytes, val_s, le).to_int()
            "ass_bottom_reserve_px" =>
              ass_bottom_reserve_px = parse_i64_bytes(bytes, val_s, le).to_int()
            "ass_scroll_area" =>
              ass_scroll_area = parse_f64_bytes(bytes, val_s, le)
            "ass_top_area" =>
              ass_top_area = parse_f64_bytes(bytes, val_s, le)
            "ass_bottom_ignore_reserve" =>
              ass_bottom_ignore_reserve = val == "1" || val == "true"
            "ass_scroll_time_ms" =>
              ass_scroll_time_ms = parse_i64_bytes(bytes, val_s, le).to_int()
            "ass_fix_time_ms" =>
              ass_fix_time_ms = parse_i64_bytes(bytes, val_s, le).to_int()
            "ass_line_gap" => ass_line_gap = parse_f64_bytes(bytes, val_s, le)
            "ass_side_margin" =>
              ass_side_margin = parse_f64_bytes(bytes, val_s, le)
            "ass_drop_overflow" =>
              ass_drop_overflow = val == "1" || val == "true"
            "lossy_marker" =>
              if !has_embed_mode {
                lossy_marker = !(val == "0" ||
                  val == "false" ||
                  val == "no" ||
                  val == "off")
              }
            "embed_mode" => {
              let mode = val.trim().to_lower().to_owned()
              if mode == "embed" || mode == "lossy" || mode == "none" {
                embed_mode = mode
                has_embed_mode = true
                if mode == "none" {
                  lossy_marker = false
                } else if mode == "lossy" {
                  lossy_marker = true
                }
              }
            }
            _ => ()
          }
        }
      }
      ls = i + 1
    }
  }
  {
    bili_xml_legacy_p8,
    ddplay_emit_color_v2,
    ass_play_res_x,
    ass_play_res_y,
    ass_reference_height,
    ass_font_name,
    ass_base_font_size,
    ass_bold,
    ass_outline,
    ass_opacity,
    ass_bottom_reserve_px,
    ass_scroll_area,
    ass_top_area,
    ass_bottom_ignore_reserve,
    ass_scroll_time_ms,
    ass_fix_time_ms,
    ass_line_gap,
    ass_side_margin,
    ass_drop_overflow,
    lossy_marker,
    embed_mode,
  }
}
