// 本适配器的 native 降级入口：供 adapters/all 汇总到注册表，由降级插件按 platform 调用。
// border/style 高级渲染弹幕的 text 即用户文字；同时从 artplayer.style 扩展提取
// danuni 支持的字号/颜色/加粗/不透明度样式提示供 RICH_TEXT 目标使用。

///|
fn parse_px_size(raw : String) -> UInt? {
  let s = raw.trim().to_owned().to_lower()
  let num = if s.has_suffix("px") && s.length() > 2 {
    s[:s.length() - 2].trim().to_owned()
  } else {
    return None
  }
  let parsed : @jsonlib.Json = try @jsonlib.parse(num) catch { _ => return None }
  match parsed {
    @jsonlib.Json::Number(v, ..) =>
      if v >= 1.0 && v <= 400.0 && !v.is_nan() && !v.is_inf() {
        Some(v.round().to_uint())
      } else {
        None
      }
    _ => None
  }
}

///|
fn parse_css_bold(v : @jsonlib.Json) -> Bool? {
  match v {
    @jsonlib.Json::String(s) => {
      let lower = s.trim().to_owned().to_lower()
      if lower == "bold" || lower == "bolder" {
        Some(true)
      } else if lower == "normal" || lower == "lighter" {
        Some(false)
      } else {
        let parsed : @jsonlib.Json = try @jsonlib.parse(lower) catch { _ => return None }
        match parsed {
          @jsonlib.Json::Number(n, ..) => Some(n >= 600.0)
          _ => None
        }
      }
    }
    @jsonlib.Json::Number(n, ..) => Some(n >= 600.0)
    _ => None
  }
}

///|
fn parse_css_opacity(v : @jsonlib.Json) -> UInt? {
  let num : Double? = match v {
    @jsonlib.Json::Number(n, ..) => Some(n)
    @jsonlib.Json::String(s) => {
      let parsed : @jsonlib.Json = try @jsonlib.parse(s.trim().to_owned()) catch { _ => return None }
      match parsed {
        @jsonlib.Json::Number(n, ..) => Some(n)
        _ => None
      }
    }
    _ => None
  }
  match num {
    Some(n) =>
      if n >= 0.0 && n <= 1.0 && !n.is_nan() && !n.is_inf() {
        let pct = (n * 100.0).round().to_int()
        let clamped = if pct < 0 { 0 } else if pct > 100 { 100 } else { pct }
        Some(clamped.reinterpret_as_uint())
      } else {
        None
      }
    None => None
  }
}

///|
pub fn downgrade_native(
  input : @adapter_api.NativeDowngradeInput,
) -> @adapter_api.NativeDowngradeResult? {
  let text : String = try @utf8.decode(input.payload.clamped_view()) catch {
    _ => return None
  }
  if text.trim().is_empty() {
    return None
  }
  let mut size_px : UInt? = None
  let mut color_argb : UInt? = None
  let mut opacity : UInt? = None
  let mut bold : Bool? = None
  match @adapter_api.native_downgrade_ext_object(input, @common.ARTPLAYER_EXT_STYLE) {
    Some(@jsonlib.Json::Object(ext_obj)) =>
      match ext_obj.get("style") {
        Some(@jsonlib.Json::Object(style)) => {
          match style.get("fontSize") {
            Some(@jsonlib.Json::String(s)) => size_px = parse_px_size(s)
            Some(@jsonlib.Json::Number(n, ..)) =>
              if n >= 1.0 && n <= 400.0 { size_px = Some(n.round().to_uint()) }
            _ => ()
          }
          match style.get("color") {
            Some(@jsonlib.Json::String(s)) =>
              color_argb = match @common.parse_css_hex_color(s) {
                Some(c) => Some(0xFF000000U | (c & 0xFFFFFFU))
                None => None
              }
            _ => ()
          }
          match style.get("fontWeight") {
            Some(v) => bold = parse_css_bold(v)
            None => ()
          }
          match style.get("opacity") {
            Some(v) => opacity = parse_css_opacity(v)
            None => ()
          }
        }
        _ => ()
      }
    _ => ()
  }
  Some({
    blocks: [{ text, size_px, color_argb, opacity, bold }],
  })
}

///|
pub const DOWNGRADE_PLATFORM : String = @common.ARTPLAYER_PLATFORM
