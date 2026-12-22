///| 纯文本简繁转换：无 protobuf 依赖，供 Full 插件与 Lite 共用。
pub(all) enum Direction {
  Unspecified
  ToSimplified
  ToTraditional
}

///|
fn insert_pairs(map : Map[Char, Char], left : String, right : String) -> Unit {
  let lefts = left.to_array()
  let rights = right.to_array()
  let n = if lefts.length() < rights.length() {
    lefts.length()
  } else {
    rights.length()
  }
  for i in 0..<n {
    if !map.contains(lefts[i]) {
      map[lefts[i]] = rights[i]
    }
  }
}

///|
fn build_trad_to_simp() -> Map[Char, Char] {
  let map : Map[Char, Char] = Map([])
  insert_pairs(map, TRAD, SIMP)
  insert_pairs(map, TRAD_VARIANTS, SIMP_VARIANTS)
  map
}

///|
fn build_simp_to_trad() -> Map[Char, Char] {
  let map : Map[Char, Char] = Map([])
  insert_pairs(map, SIMP, TRAD)
  map
}

///|
let trad_to_simp_map : Map[Char, Char] = build_trad_to_simp()

///|
let simp_to_trad_map : Map[Char, Char] = build_simp_to_trad()

///|
fn sort_phrase_index(
  index : Map[Char, Array[(Array[Char], String)]],
) -> Map[Char, Array[(Array[Char], String)]] {
  let keys = index.keys().collect()
  for first in keys {
    let bucket = index.get(first).unwrap()
    bucket.sort_by(fn(a, b) {
      let la = a.0.length()
      let lb = b.0.length()
      if la > lb {
        -1
      } else if la < lb {
        1
      } else {
        0
      }
    })
    index[first] = bucket
  }
  index
}

///|
fn build_phrase_index(
  pairs : Array[(String, String)],
) -> Map[Char, Array[(Array[Char], String)]] {
  let index : Map[Char, Array[(Array[Char], String)]] = Map([])
  for (from, to) in pairs {
    let chars = from.to_array()
    if chars.length() == 0 {
      continue
    }
    let first = chars[0]
    match index.get(first) {
      Some(bucket) => bucket.push((chars, to))
      None => index[first] = [(chars, to)]
    }
  }
  sort_phrase_index(index)
}

///|
fn build_custom_index(
  entries : Array[(String, String)],
) -> Map[Char, Array[(Array[Char], String)]] {
  let index : Map[Char, Array[(Array[Char], String)]] = Map([])
  let seen : Map[String, Bool] = Map([])
  for (from, to) in entries {
    if from.length() == 0 || from == to || seen.contains(from) {
      continue
    }
    seen[from] = true
    let chars = from.to_array()
    let first = chars[0]
    match index.get(first) {
      Some(bucket) => bucket.push((chars, to))
      None => index[first] = [(chars, to)]
    }
  }
  sort_phrase_index(index)
}

///|
fn match_phrase(
  src : Array[Char],
  pos : Int32,
  bucket : Array[(Array[Char], String)],
) -> (Int32, String)? {
  let n = src.length()
  let mut i = 0
  while i < bucket.length() {
    let (chars, replacement) = bucket[i]
    let m = chars.length()
    if pos + m <= n {
      let mut j = 0
      while j < m && src[pos + j] == chars[j] {
        j += 1
      }
      if j == m {
        return Some((m, replacement))
      }
    }
    i += 1
  }
  None
}

///|
fn slice_to_string(src : Array[Char], start : Int32, len : Int32) -> String {
  let out = StringBuilder()
  for k in start..<(start + len) {
    out.write_char(src[k])
  }
  out.to_string()
}

///|
fn convert_single_pass(
  text : String,
  custom_index : Map[Char, Array[(Array[Char], String)]],
  phrase_index : Map[Char, Array[(Array[Char], String)]],
  char_map : Map[Char, Char],
) -> String {
  let src = text.to_array()
  let n = src.length()
  let out = StringBuilder()
  let mut changed = false
  let mut i = 0
  while i < n {
    let c = src[i]
    let mut matched_len = 0
    let mut matched_repl = ""
    let mut hit = false
    match custom_index.get(c) {
      Some(bucket) =>
        match match_phrase(src, i, bucket) {
          Some((len, repl)) => {
            hit = true
            matched_len = len
            matched_repl = repl
          }
          None => ()
        }
      None => ()
    }
    if !hit {
      match phrase_index.get(c) {
        Some(bucket) =>
          match match_phrase(src, i, bucket) {
            Some((len, repl)) => {
              hit = true
              matched_len = len
              matched_repl = repl
            }
            None => ()
          }
        None => ()
      }
    }
    if hit {
      if slice_to_string(src, i, matched_len) != matched_repl {
        changed = true
      }
      out.write_string(matched_repl)
      i += matched_len
    } else {
      match char_map.get(c) {
        Some(mapped) => {
          if mapped != c {
            changed = true
          }
          out.write_char(mapped)
        }
        None => out.write_char(c)
      }
      i += 1
    }
  }
  if changed {
    out.to_string()
  } else {
    text
  }
}

///|
let s2t_phrase_index : Map[Char, Array[(Array[Char], String)]] = build_phrase_index(
  s2t_phrases,
)

///|
let t2s_phrase_index : Map[Char, Array[(Array[Char], String)]] = build_phrase_index(
  t2s_phrases,
)

///|
/// 单次扫描转换纯文本：custom_entries 优先于内置词条与字表，替换结果不再重扫。
pub fn convert_text(
  text : String,
  direction : Direction,
  custom_entries? : Array[(String, String)] = [],
) -> String {
  match direction {
    Unspecified => text
    ToSimplified => {
      let custom_index = build_custom_index(custom_entries)
      convert_single_pass(
        text, custom_index, t2s_phrase_index, trad_to_simp_map,
      )
    }
    ToTraditional => {
      let custom_index = build_custom_index(custom_entries)
      convert_single_pass(
        text, custom_index, s2t_phrase_index, simp_to_trad_map,
      )
    }
  }
}

///|
pub fn to_simplified(
  text : String,
  custom_entries? : Array[(String, String)] = [],
) -> String {
  convert_text(text, ToSimplified, custom_entries=custom_entries)
}

///|
pub fn to_traditional(
  text : String,
  custom_entries? : Array[(String, String)] = [],
) -> String {
  convert_text(text, ToTraditional, custom_entries=custom_entries)
}
