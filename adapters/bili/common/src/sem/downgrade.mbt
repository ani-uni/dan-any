// bili 高级弹幕降级：解释 mode 7（JSON 数组）/ mode 8（JS 代码）/ mode 9（BAS 脚本）/ command 卡片载荷。
//
// 依据官方播放器行为与实测样本：
// - mode 7 是 14 元 JSON 数组 [x, y, alpha"起-止", 存活秒, 文本, rotZ, rotY, ex, ey, 位移ms, 延迟ms, 描边, 字体, 缓动]，
//   官方屏蔽匹配取 JSON.parse(text)[4]；[2] 起始透明度可映射为 opacity（0..100）。
// - mode 9 是 BAS 脚本：`def text <id> { content = "..." ... }`，一个脚本可含多个 text 对象
//   （常见为原文 + 译文）；fontSize 多为播放器高度百分比（标准模型无等价字段，仅绝对像素值映射 size_px），
//   color 为 0xRRGGBB，alpha 为 0..1，bold 为 0/1。
// - mode 8 是 JS 代码（如 `Player.seek(0);`），没有可展示文字。
// - bili.command 卡片的 content 本身即为卡片展示文案。

///|
const ADV_ALPHA_INDEX : Int = 2

///|
const ADV_TEXT_INDEX : Int = 4

///|
const BAS_TEXT_DEF : String = "def text "

///|
/// JSON 字符串字面量解码；解码失败返回 None。
fn json_string_literal(raw : String) -> String? {
  let parsed : @json.Json = try @json.parse("\"" + raw + "\"") catch { _ => return None }
  match parsed {
    @json.Json::String(s) => Some(s)
    _ => None
  }
}

///|
/// native 载荷 → UTF-8 文本；解码失败返回 None。
fn payload_text(payload : Bytes) -> String? {
  try Some(@utf8.decode(payload.clamped_view())) catch { _ => None }
}

///|
/// BAS 字符串字面量：值必须是被双引号包围的字符串（裸数字/布尔/表达式不是可展示文字），
/// 去掉引号并解 JSON 转义。
fn bas_string_literal(raw : String) -> String? {
  let trimmed = raw.trim().to_owned()
  if trimmed.length() < 2 || !trimmed.has_prefix("\"") || !trimmed.has_suffix("\"") {
    return None
  }
  json_string_literal(trimmed[1:trimmed.length() - 1].to_owned())
}

///|
/// 从 `from` 起（UTF-16 单位）查找子串，返回全串下标；未找到返回 None。
fn find_from(text : String, needle : String, from : Int) -> Int? {
  if from >= text.length() {
    return None
  }
  text[from:].find(needle).map(i => i + from)
}

///|
/// 取 `at` 处的码点；越界返回 None。
fn code_at(text : String, at : Int) -> Int? {
  text.get_char(at).map(c => c.to_int())
}

///|
/// 0..1 浮点透明度 → 0..100 不透明度百分比；越界或非法返回 None。
fn alpha_to_opacity(raw : String) -> UInt? {
  let trimmed = raw.trim().to_owned()
  if trimmed.is_empty() {
    return None
  }
  let parsed : Double? = try Some(@string.parse_double(trimmed)) catch { _ => None }
  match parsed {
    Some(v) =>
      if v < 0.0 || v > 1.0 || v.is_nan() || v.is_inf() {
        None
      } else {
        let pct = (v * 100.0).round().to_int()
        let clamped = if pct < 0 { 0 } else if pct > 100 { 100 } else { pct }
        Some(clamped.reinterpret_as_uint())
      }
    None => None
  }
}

///|
/// 去掉 BAS 值后面的 `//` 注释；字符串字面量内部的 `//` 不动。
fn strip_line_comment(value : String) -> String {
  let mut in_str = false
  let mut escaped = false
  let mut i = 0
  while i < value.length() {
    let ch = code_at(value, i).unwrap_or(0)
    if in_str {
      if escaped {
        escaped = false
      } else if ch == 92 {
        escaped = true
      } else if ch == 34 {
        in_str = false
      }
    } else if ch == 34 {
      in_str = true
    } else if ch == 47 && code_at(value, i + 1) == Some(47) {
      return value[:i].trim().to_owned()
    }
    i = i + 1
  }
  value
}

///|
/// BAS 块内按行查找 `key = value`，返回去掉行尾注释的原始值；未找到返回 None。
fn bas_prop(block : String, key : String) -> String? {
  for line in block.split("\n") {
    let trimmed = line.trim().to_owned()
    if !trimmed.has_prefix(key) {
      continue
    }
    // key 后必须紧跟空白或 `=`，排除 fontSize 匹配到 fontSizeX 这类前缀
    match code_at(trimmed, key.length()) {
      Some(32) | Some(9) | Some(61) => ()
      _ => continue
    }
    let eq = match trimmed.find("=") {
      Some(i) => i
      None => continue
    }
    return Some(strip_line_comment(trimmed[eq + 1:].trim().to_owned()))
  }
  None
}

///|
/// mode 7 JSON 数组 → 单个文字块（文本在 [4]，起始透明度在 [2] `"start-end"`）。
fn downgrade_adv(text : String) -> @adapter_api.NativeDowngradeResult? {
  let parsed : @json.Json = try @json.parse(text) catch { _ => return None }
  let arr = match parsed {
    @json.Json::Array(a) => a
    _ => return None
  }
  if arr.length() <= ADV_TEXT_INDEX {
    return None
  }
  let body = match arr[ADV_TEXT_INDEX] {
    @json.Json::String(s) => s
    _ => return None
  }
  if body.trim().is_empty() {
    return None
  }
  let opacity = match arr[ADV_ALPHA_INDEX] {
    @json.Json::String(s) =>
      match s.find("-") {
        Some(dash) => alpha_to_opacity(s[:dash].to_owned())
        None => alpha_to_opacity(s)
      }
    @json.Json::Number(n, ..) =>
      if n >= 0.0 && n <= 1.0 && !n.is_nan() && !n.is_inf() {
        Some((n * 100.0).round().to_int().reinterpret_as_uint())
      } else {
        None
      }
    _ => None
  }
  Some({
    blocks: [{ text: body, size_px: None, color_argb: None, opacity, bold: None }],
  })
}

///|
/// 从 `from` 起找到配平的 `{ ... }`，返回块内文本；找不到返回 None。
fn bas_block_body(text : String, from : Int) -> String? {
  let open = match find_from(text, "{", from) {
    Some(i) => i
    None => return None
  }
  let limit = match find_from(text, BAS_TEXT_DEF, open) {
    Some(i) => i
    None => text.length()
  }
  let mut depth = 0
  let mut in_str = false
  let mut escaped = false
  let mut i = open
  while i < limit {
    let ch = code_at(text, i).unwrap_or(0)
    if in_str {
      if escaped {
        escaped = false
      } else if ch == 92 {
        escaped = true
      } else if ch == 34 {
        in_str = false
      }
    } else if ch == 34 {
      in_str = true
    } else if ch == 123 {
      depth = depth + 1
    } else if ch == 125 {
      depth = depth - 1
      if depth == 0 {
        return Some(text[open + 1:i].to_owned())
      }
    }
    i = i + 1
  }
  None
}

///|
/// BAS 字号：仅绝对像素值映射 size_px（百分比值是播放器高度占比，标准模型无等价字段）。
fn bas_font_size(raw : String) -> UInt? {
  if raw.has_suffix("%") || raw.length() == 0 {
    return None
  }
  let parsed : Double? = try Some(@string.parse_double(raw)) catch { _ => None }
  match parsed {
    Some(v) =>
      if v < 1.0 || v > 400.0 || v.is_nan() || v.is_inf() {
        None
      } else {
        Some(v.round().to_uint())
      }
    None => None
  }
}

///|
/// BAS 颜色 `0xRRGGBB` → 0xFFRRGGBB。
fn bas_color(raw : String) -> UInt? {
  if !(raw.has_prefix("0x") || raw.has_prefix("0X")) || raw.length() != 8 {
    return None
  }
  match hex_decode(raw[2:].to_owned()) {
    Some(b) =>
      Some(
        0xFF000000U |
        (b[0].to_uint() << 16) |
        (b[1].to_uint() << 8) |
        b[2].to_uint(),
      )
    None => None
  }
}

///|
/// mode 9 BAS 脚本 → 按 def 顺序的文字块（仅 text 对象的 content）。
fn downgrade_bas(text : String) -> @adapter_api.NativeDowngradeResult? {
  let blocks : Array[@adapter_api.NativeDowngradeBlock] = []
  let mut cursor = 0
  while true {
    let hit = match find_from(text, BAS_TEXT_DEF, cursor) {
      Some(i) => i
      None => break
    }
    let body = match bas_block_body(text, hit + BAS_TEXT_DEF.length()) {
      Some(b) => b
      None => break
    }
    cursor = hit + BAS_TEXT_DEF.length()
    let content_raw = match bas_prop(body, "content") {
      Some(v) => v
      None => continue
    }
    let body_text = match bas_string_literal(content_raw) {
      Some(t) => t
      None => continue
    }
    if body_text.trim().is_empty() {
      continue
    }
    let size_px = match bas_prop(body, "fontSize") {
      Some(v) => bas_font_size(v)
      None => None
    }
    let color_argb = match bas_prop(body, "color") {
      Some(v) => bas_color(v)
      None => None
    }
    let opacity = match bas_prop(body, "alpha") {
      Some(v) => alpha_to_opacity(v)
      None => None
    }
    let bold = match bas_prop(body, "bold") {
      Some(v) => Some(v == "1" || v == "true")
      None => None
    }
    blocks.push({ text: body_text, size_px, color_argb, opacity, bold })
  }
  if blocks.length() == 0 {
    None
  } else {
    Some({ blocks, })
  }
}

///|
/// bili 高级弹幕降级函数：按来源扩展区分 command 卡片与 mode 7/8/9；无扩展时按载荷形态回退。
pub fn downgrade_native(
  input : @adapter_api.NativeDowngradeInput,
) -> @adapter_api.NativeDowngradeResult? {
  let text = match payload_text(input.payload) {
    Some(t) => t
    None => return None
  }
  if input.extensions.iter().any(e => e.payload_type == "bili.command") {
    if text.trim().is_empty() {
      return None
    }
    return Some({
      blocks: [{ text, size_px: None, color_argb: None, opacity: None, bold: None }],
    })
  }
  match @adapter_api.native_downgrade_ext_int(input, "bili.origin_mode", "mode") {
    Some(7) => downgrade_adv(text)
    Some(8) => None
    Some(9) => downgrade_bas(text)
    _ =>
      if text.trim().has_prefix("[") {
        downgrade_adv(text)
      } else if text.contains(BAS_TEXT_DEF) {
        downgrade_bas(text)
      } else {
        None
      }
  }
}
