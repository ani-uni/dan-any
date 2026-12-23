pub(all) struct ParsedRule {
  pattern : String
  is_regex : Bool
  flags : String
}

pub(all) struct CompiledRule {
  raw : String
  pattern : String
  is_regex : Bool
  regex : Regex?
  literal_lower : String
  invalid_regex : Bool
}

fn is_space_char(c : Char) -> Bool {
  c == ' ' ||
  c == '\t' ||
  c == '\n' ||
  c == '\r' ||
  c == '\u{000B}' ||
  c == '\u{000C}' ||
  c == '\u{00A0}' ||
  c == '\u{2028}' ||
  c == '\u{2029}' ||
  c == '\u{FEFF}' ||
  c.is_whitespace()
}

fn is_ascii_lower_char(c : Char) -> Bool {
  c >= 'a' && c <= 'z'
}

fn ascii_lower_char(c : Char) -> Char {
  if c >= 'A' && c <= 'Z' {
    (c.to_int() + 32).unsafe_to_char()
  } else {
    c
  }
}

fn ascii_lower_string(s : String) -> String {
  let sb = StringBuilder()
  for c in s {
    sb.write_char(ascii_lower_char(c))
  }
  sb.to_string()
}

fn slice_string(chars : Array[Char], start : Int, end : Int) -> String {
  let sb = StringBuilder()
  for i in start..<end {
    sb.write_char(chars[i])
  }
  sb.to_string()
}

fn try_consume_regex_token(chars : Array[Char], start : Int) -> Int {
  let n = chars.length()
  let mut j = start + 1
  while j < n {
    let c = chars[j]
    if c == '\\' {
      j += 2
      continue
    }
    if c == '/' {
      let mut k = j + 1
      while k < n && is_ascii_lower_char(chars[k]) {
        k += 1
      }
      let mut w = k
      while w < n && is_space_char(chars[w]) {
        w += 1
      }
      if w == n || chars[w] == ',' {
        return w
      }
    }
    j += 1
  }
  -1
}

pub fn split_blocked_words(raw : String) -> Array[String] {
  let src = raw.to_array()
  let norm : Array[Char] = Array(capacity=src.length())
  for c in src {
    if c == '，' {
      norm.push(',')
    } else {
      norm.push(c)
    }
  }
  let n = norm.length()
  let segments : Array[String] = []
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let c = norm[i]
    if c == '/' {
      let end = try_consume_regex_token(norm, i)
      if end > i {
        for k in i..<end {
          buf.write_char(norm[k])
        }
        i = end
        continue
      }
      buf.write_char(c)
      i += 1
    } else if c == ',' {
      segments.push(buf.to_string())
      buf.reset()
      i += 1
    } else {
      buf.write_char(c)
      i += 1
    }
  }
  segments.push(buf.to_string())
  let out : Array[String] = []
  for seg in segments {
    let trimmed = seg.trim().to_owned()
    if trimmed.length() > 0 {
      out.push(trimmed)
    }
  }
  out
}

pub fn parse_blocked_word(segment : String) -> ParsedRule {
  let chars = segment.to_array()
  let n = chars.length()
  if n >= 3 && chars[0] == '/' {
    let mut j = n - 1
    while j >= 2 {
      if chars[j] == '/' {
        let mut flags_ok = true
        for k in (j + 1)..<n {
          if !is_ascii_lower_char(chars[k]) {
            flags_ok = false
            break
          }
        }
        if flags_ok {
          let pattern = slice_string(chars, 1, j)
          let flags_sb = StringBuilder()
          for k in (j + 1)..<n {
            let c = chars[k]
            if c != 'g' && c != 'y' {
              flags_sb.write_char(c)
            }
          }
          return { pattern, is_regex: true, flags: flags_sb.to_string() }
        }
      }
      j -= 1
    }
  }
  { pattern: segment, is_regex: false, flags: "" }
}

pub fn compile_rule(
  pattern : String,
  is_regex : Bool,
  flags? : String = "",
) -> CompiledRule {
  let literal_lower = ascii_lower_string(pattern)
  if is_regex {
    match compile(pattern, flags=flags) {
      Ok(re) =>
        {
          raw: pattern,
          pattern,
          is_regex: true,
          regex: Some(re),
          literal_lower,
          invalid_regex: false,
        }
      Err(_) =>
        {
          raw: pattern,
          pattern,
          is_regex: true,
          regex: None,
          literal_lower,
          invalid_regex: true,
        }
    }
  } else {
    {
      raw: pattern,
      pattern,
      is_regex: false,
      regex: None,
      literal_lower,
      invalid_regex: false,
    }
  }
}

pub fn CompiledRule::matches(self : CompiledRule, text : String) -> Bool {
  if self.is_regex && !self.invalid_regex {
    match self.regex {
      Some(re) => re.is_match(text)
      None => false
    }
  } else {
    ascii_lower_string(text).contains(self.literal_lower)
  }
}
