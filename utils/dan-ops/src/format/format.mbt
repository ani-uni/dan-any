fn ascii_lower_char(c : Char) -> Char {
  if c >= 'A' && c <= 'Z' {
    (c.to_int() + 32).unsafe_to_char()
  } else {
    c
  }
}

pub fn resolve_gradient_skin(name : String) -> Array[UInt]? {
  let trimmed = name.trim().to_owned()
  let sb = StringBuilder()
  for c in trimmed.to_array() {
    sb.write_char(ascii_lower_char(c))
  }
  let key = sb.to_string()
  if key == "bilibili" {
    Some([16478873U, 3389695U])
  } else if key == "sweet" {
    Some([16739211U, 10639871U])
  } else if key == "cyber" {
    Some([65415U, 6352895U])
  } else if key == "sunset" {
    Some([16754470U, 16732754U])
  } else if key == "ocean" {
    Some([3027346U, 1835007U])
  } else if key == "mint" {
    Some([4450683U, 3733975U])
  } else if key == "rainbow" {
    Some([16711680U, 16753920U, 16776960U, 65280U, 65535U, 255U, 8388863U])
  } else {
    None
  }
}

fn lerp_channel(a : UInt, b : UInt, shift : Int, frac : Double) -> UInt {
  let ca = ((a >> shift) & 0xFFU).to_double()
  let cb = ((b >> shift) & 0xFFU).to_double()
  let v = (ca + (cb - ca) * frac + 0.5).floor().to_int()
  let clamped = if v < 0 {
    0
  } else if v > 255 {
    255
  } else {
    v
  }
  clamped.reinterpret_as_uint()
}

pub fn lerp_rgb(a : UInt, b : UInt, frac : Double) -> UInt {
  let r = lerp_channel(a, b, 16, frac)
  let g = lerp_channel(a, b, 8, frac)
  let bl = lerp_channel(a, b, 0, frac)
  (r << 16) | (g << 8) | bl
}

pub fn sample_gradient_rgb(stops : Array[UInt], pos : Double) -> UInt {
  if stops.length() == 0 {
    return 0xFFFFFFU
  }
  if stops.length() == 1 {
    return stops[0]
  }
  let clamped = if pos < 0.0 {
    0.0
  } else if pos > 1.0 {
    1.0
  } else {
    pos
  }
  let span = stops.length() - 1
  let t = clamped * span.to_double()
  let mut i = t.floor().to_int()
  if i < 0 {
    i = 0
  }
  if i > span - 1 {
    i = span - 1
  }
  let frac = t - i.to_double()
  lerp_rgb(stops[i], stops[i + 1], frac)
}

fn format_one_decimal(value : Double) -> String {
  let tenths = (value * 10.0 + 0.5).floor().to_int()
  let whole = tenths / 10
  let frac = tenths % 10
  "\{whole}.\{frac}"
}

pub fn format_compact_count(count : Int, compact : Bool) -> String {
  if !compact {
    return count.to_string()
  }
  if count >= 10000 {
    let v = count.to_double() / 10000.0
    "\{format_one_decimal(v)}w"
  } else if count >= 1000 {
    let v = count.to_double() / 1000.0
    "\{format_one_decimal(v)}k"
  } else {
    count.to_string()
  }
}

pub fn format_like_badge(
  like_count : Int,
  min_display : Int,
  hot_threshold : Int,
  normal_icon : String,
  hot_icon : String,
  separator : String,
  compact : Bool,
) -> String? {
  if like_count < min_display {
    return None
  }
  let icon = if like_count >= hot_threshold {
    hot_icon
  } else {
    normal_icon
  }
  Some(
    "\{separator}\{icon}\{format_compact_count(like_count, compact)}",
  )
}

fn is_suffix_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

fn is_suffix_space(c : Char) -> Bool {
  c == ' ' || c == '\u{200A}'
}

pub fn strip_count_suffix(text : String) -> String {
  let chars = text.to_array()
  let n = chars.length()
  let mut j = n
  while j > 0 && is_suffix_digit(chars[j - 1]) {
    j -= 1
  }
  if j == n {
    return text
  }
  let mut k = j
  if k > 0 && is_suffix_space(chars[k - 1]) {
    k -= 1
  }
  if k < 2 {
    return text
  }
  let x = chars[k - 1]
  if (x != 'x' && x != 'X') || !is_suffix_space(chars[k - 2]) {
    return text
  }
  let base_end = k - 2
  let sb = StringBuilder()
  for i in 0..<base_end {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

fn matches_token(chars : Array[Char], start : Int, token : String) -> Bool {
  let t = token.to_array()
  if start + t.length() > chars.length() {
    return false
  }
  for i in 0..<t.length() {
    if chars[start + i] != t[i] {
      return false
    }
  }
  true
}

pub fn format_count_suffix(
  text : String,
  count : Int,
  template : String,
) -> String {
  let chars = template.to_array()
  let sb = StringBuilder()
  let count_str = count.to_string()
  let mut i = 0
  while i < chars.length() {
    if matches_token(chars, i, "{text}") {
      sb.write_string(text)
      i += 6
    } else if matches_token(chars, i, "{count}") {
      sb.write_string(count_str)
      i += 7
    } else {
      sb.write_char(chars[i])
      i += 1
    }
  }
  sb.to_string()
}
