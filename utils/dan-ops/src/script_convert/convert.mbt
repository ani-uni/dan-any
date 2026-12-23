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
  insert_pairs(map, bij_trad, bij_simp)
  insert_pairs(map, t2s_extra_trad, t2s_extra_simp)
  map
}

///|
fn build_simp_to_trad() -> Map[Char, Char] {
  let map : Map[Char, Char] = Map([])
  insert_pairs(map, bij_simp, bij_trad)
  insert_pairs(map, s2t_extra_simp, s2t_extra_trad)
  map
}

///|
let trad_to_simp_cache : Ref[Map[Char, Char]?] = { val: None }

///|
let simp_to_trad_cache : Ref[Map[Char, Char]?] = { val: None }

///|
fn get_trad_to_simp_map() -> Map[Char, Char] {
  match trad_to_simp_cache.val {
    Some(m) => m
    None => {
      let m = build_trad_to_simp()
      trad_to_simp_cache.val = Some(m)
      m
    }
  }
}

///|
fn get_simp_to_trad_map() -> Map[Char, Char] {
  match simp_to_trad_cache.val {
    Some(m) => m
    None => {
      let m = build_simp_to_trad()
      simp_to_trad_cache.val = Some(m)
      m
    }
  }
}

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
fn bucket_has_key(
  bucket : Array[(Array[Char], String)],
  chars : Array[Char],
) -> Bool {
  let m = chars.length()
  for entry in bucket {
    if entry.0.length() == m {
      let mut eq = true
      for j in 0..<m {
        if entry.0[j] != chars[j] {
          eq = false
          break
        }
      }
      if eq {
        return true
      }
    }
  }
  false
}

///|
fn insert_packed_phrases(
  index : Map[Char, Array[(Array[Char], String)]],
  packed : String,
) -> Unit {
  if packed.length() == 0 {
    return
  }
  for item_view in packed.split("|") {
    let item = item_view.to_owned()
    match item.find("=") {
      Some(eq) =>
        if eq > 0 && eq + 1 < item.length() {
          let from = item[:eq].to_owned()
          let to = item[eq + 1:].to_owned()
          let chars = from.to_array()
          if chars.length() > 0 {
            let first = chars[0]
            match index.get(first) {
              Some(bucket) =>
                if !bucket_has_key(bucket, chars) {
                  bucket.push((chars, to))
                }
              None => index[first] = [(chars, to)]
            }
          }
        }
      None => ()
    }
  }
}

///|
fn build_packed_index(
  primary : String,
  secondary : String,
) -> Map[Char, Array[(Array[Char], String)]] {
  let index : Map[Char, Array[(Array[Char], String)]] = Map([])
  insert_packed_phrases(index, primary)
  insert_packed_phrases(index, secondary)
  sort_phrase_index(index)
}

///|
let s2t_ortho_cache : Ref[Map[Char, Array[(Array[Char], String)]]?] = {
  val: None,
}

///|
let t2s_ortho_cache : Ref[Map[Char, Array[(Array[Char], String)]]?] = {
  val: None,
}

///|
let s2t_regional_cache : Ref[Map[Char, Array[(Array[Char], String)]]?] = {
  val: None,
}

///|
let t2s_regional_cache : Ref[Map[Char, Array[(Array[Char], String)]]?] = {
  val: None,
}

///|
fn get_s2t_phrase_index(
  regional : Bool,
) -> Map[Char, Array[(Array[Char], String)]] {
  if regional {
    match s2t_regional_cache.val {
      Some(idx) => idx
      None => {
        let idx = build_packed_index(s2t_regional_packed, s2t_ortho_packed)
        s2t_regional_cache.val = Some(idx)
        idx
      }
    }
  } else {
    match s2t_ortho_cache.val {
      Some(idx) => idx
      None => {
        let idx = build_packed_index(s2t_ortho_packed, "")
        s2t_ortho_cache.val = Some(idx)
        idx
      }
    }
  }
}

///|
fn get_t2s_phrase_index(
  regional : Bool,
) -> Map[Char, Array[(Array[Char], String)]] {
  if regional {
    match t2s_regional_cache.val {
      Some(idx) => idx
      None => {
        let idx = build_packed_index(t2s_regional_packed, t2s_ortho_packed)
        t2s_regional_cache.val = Some(idx)
        idx
      }
    }
  } else {
    match t2s_ortho_cache.val {
      Some(idx) => idx
      None => {
        let idx = build_packed_index(t2s_ortho_packed, "")
        t2s_ortho_cache.val = Some(idx)
        idx
      }
    }
  }
}

///|
fn build_custom_index(
  entries : Array[(String, String)],
) -> Map[Char, Array[(Array[Char], String)]] {
  let index : Map[Char, Array[(Array[Char], String)]] = Map([])
  if entries.length() == 0 {
    return index
  }
  for (from, to) in entries {
    if from.length() == 0 || from == to {
      continue
    }
    let chars = from.to_array()
    let first = chars[0]
    match index.get(first) {
      Some(bucket) =>
        if !bucket_has_key(bucket, chars) {
          bucket.push((chars, to))
        }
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
    if custom_index.length() > 0 {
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
/// 单次扫描转换纯文本：custom_entries 优先于内置词条与字表，regional 默认关闭仅做字形与正字消歧。
pub fn convert_text(
  text : String,
  direction : Direction,
  custom_entries? : Array[(String, String)] = [],
  regional? : Bool = false,
) -> String {
  match direction {
    Unspecified => text
    ToSimplified => {
      let custom_index = build_custom_index(custom_entries)
      convert_single_pass(
        text,
        custom_index,
        get_t2s_phrase_index(regional),
        get_trad_to_simp_map(),
      )
    }
    ToTraditional => {
      let custom_index = build_custom_index(custom_entries)
      convert_single_pass(
        text,
        custom_index,
        get_s2t_phrase_index(regional),
        get_simp_to_trad_map(),
      )
    }
  }
}

///|
pub fn to_simplified(
  text : String,
  custom_entries? : Array[(String, String)] = [],
  regional? : Bool = false,
) -> String {
  convert_text(
    text,
    ToSimplified,
    custom_entries=custom_entries,
    regional=regional,
  )
}

///|
pub fn to_traditional(
  text : String,
  custom_entries? : Array[(String, String)] = [],
  regional? : Bool = false,
) -> String {
  convert_text(
    text,
    ToTraditional,
    custom_entries=custom_entries,
    regional=regional,
  )
}
