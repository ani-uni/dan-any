// Lite-native content and field distribution statistics.

fn compare_strings(a : String, b : String) -> Int32 {
  let ba = @utf8.encode(a)
  let bb = @utf8.encode(b)
  let n = if ba.length() < bb.length() { ba.length() } else { bb.length() }
  for i in 0..<n {
    let x = ba[i].to_int()
    let y = bb[i].to_int()
    if x < y {
      return -1
    } else if x > y {
      return 1
    }
  }
  if ba.length() < bb.length() {
    -1
  } else if ba.length() > bb.length() {
    1
  } else {
    0
  }
}

fn compare_string_count(a : (String, UInt), b : (String, UInt)) -> Int32 {
  if a.1 > b.1 {
    -1
  } else if a.1 < b.1 {
    1
  } else {
    compare_strings(a.0, b.0)
  }
}

fn compare_int_count(a : (Int, UInt), b : (Int, UInt)) -> Int32 {
  if a.1 > b.1 {
    -1
  } else if a.1 < b.1 {
    1
  } else if a.0 < b.0 {
    -1
  } else if a.0 > b.0 {
    1
  } else {
    0
  }
}

fn take_limit(top_n : UInt, len : Int) -> Int {
  let n = top_n.to_int64()
  let l = len.to_int64()
  if n < l { n.to_int() } else { len }
}

fn inc_int(map : Map[Int, UInt], key : Int) -> Unit {
  match map.get(key) {
    Some(c) => map[key] = c + 1U
    None => map[key] = 1U
  }
}

fn inc_string(map : Map[String, UInt], key : String) -> Unit {
  match map.get(key) {
    Some(c) => map[key] = c + 1U
    None => map[key] = 1U
  }
}

fn write_count_header(buf : Buffer, total : UInt, filtered : UInt) -> Unit {
  buf.write_string_utf8("{\"total_records\":")
  @model.write_u64_ascii(buf, total.to_uint64())
  buf.write_string_utf8(",\"filtered_records\":")
  @model.write_u64_ascii(buf, filtered.to_uint64())
}

fn write_numeric_dist(
  buf : Buffer,
  name : String,
  items : Array[(Int, UInt)],
  top_n : UInt,
  min_count : UInt,
) -> Unit {
  let candidates : Array[(Int, UInt)] = []
  for item in items {
    if item.1 >= min_count {
      candidates.push(item)
    }
  }
  candidates.sort_by(compare_int_count)
  let limit = take_limit(top_n, candidates.length())
  buf.write_string_utf8(",\"")
  buf.write_string_utf8(name)
  buf.write_string_utf8("\":[")
  for i in 0..<limit {
    if i > 0 {
      buf.write_byte(b',')
    }
    buf.write_string_utf8("{\"key\":")
    write_json_i64(buf, candidates[i].0.to_int64())
    buf.write_string_utf8(",\"count\":")
    @model.write_u64_ascii(buf, candidates[i].1.to_uint64())
    buf.write_byte(b'}')
  }
  buf.write_byte(b']')
}

fn write_string_dist(
  buf : Buffer,
  name : String,
  items : Array[(String, UInt)],
  top_n : UInt,
  min_count : UInt,
) -> Unit {
  let candidates : Array[(String, UInt)] = []
  for item in items {
    if item.1 >= min_count {
      candidates.push(item)
    }
  }
  candidates.sort_by(compare_string_count)
  let limit = take_limit(top_n, candidates.length())
  buf.write_string_utf8(",\"")
  buf.write_string_utf8(name)
  buf.write_string_utf8("\":[")
  for i in 0..<limit {
    if i > 0 {
      buf.write_byte(b',')
    }
    buf.write_string_utf8("{\"key\":")
    write_json_str(buf, candidates[i].0)
    buf.write_string_utf8(",\"count\":")
    @model.write_u64_ascii(buf, candidates[i].1.to_uint64())
    buf.write_byte(b'}')
  }
  buf.write_byte(b']')
}

///| Exact text frequency distribution, sorted by count desc then text asc.
///| Empty texts are skipped; `min_count` and `top_n` apply to the entries.
///| JSON: `{"total_records":...,"filtered_records":...,"unique_contents":...,
///| "entries":[{"text":...,"count":...},...],"algorithm_id":...,"algorithm_version":...}`.
pub fn content_stats_lite_json(
  records : Array[@model.LiteRecord],
  opts : LiteAnalyticsOptions,
) -> Result[String, String] {
  match validate_options(opts) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let top_n = match positive_or_default(opts.top_n, "INVALID_TOP_N") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let min_count = match positive_or_default(opts.min_count, "INVALID_MIN_COUNT") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let total = records.length().reinterpret_as_uint()
  let (kept, _) = filter_records(records, opts.filter)
  let filtered = kept.length().reinterpret_as_uint()
  let counts : Map[String, UInt] = Map([])
  for r in kept {
    if !r.text.is_empty() {
      inc_string(counts, r.text)
    }
  }
  let entries : Array[(String, UInt)] = []
  for (text, count) in counts {
    if count >= min_count {
      entries.push((text, count))
    }
  }
  entries.sort_by(compare_string_count)
  let limit = take_limit(top_n, entries.length())
  let buf = Buffer(capacity=256)
  write_count_header(buf, total, filtered)
  buf.write_string_utf8(",\"unique_contents\":")
  @model.write_u64_ascii(buf, counts.length().reinterpret_as_uint().to_uint64())
  buf.write_string_utf8(",\"entries\":[")
  for i in 0..<limit {
    if i > 0 {
      buf.write_byte(b',')
    }
    buf.write_string_utf8("{\"text\":")
    write_json_str(buf, entries[i].0)
    buf.write_string_utf8(",\"count\":")
    @model.write_u64_ascii(buf, entries[i].1.to_uint64())
    buf.write_byte(b'}')
  }
  buf.write_byte(b']')
  write_algorithm_tail(buf)
  buf.write_byte(b'}')
  Ok(@model.decode_utf8_lossy(buf.to_bytes(), 0, buf.to_bytes().length()))
}

///| Field distributions for placement, color (`#RRGGBB`), font_size, author and source_tag.
///| Each distribution is sorted by count desc then key asc, filtered by `min_count`
///| and truncated to `top_n`; empty authors and source_tags are excluded.
///| All five arrays use `{"key":...,"count":...}` entries (numeric key for
///| placements/font_sizes, string key for colors/authors/sources).
pub fn field_stats_lite_json(
  records : Array[@model.LiteRecord],
  opts : LiteAnalyticsOptions,
) -> Result[String, String] {
  match validate_options(opts) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let top_n = match positive_or_default(opts.top_n, "INVALID_TOP_N") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let min_count = match positive_or_default(opts.min_count, "INVALID_MIN_COUNT") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let total = records.length().reinterpret_as_uint()
  let (kept, _) = filter_records(records, opts.filter)
  let filtered = kept.length().reinterpret_as_uint()
  let placements : Map[Int, UInt] = Map([])
  let colors : Map[String, UInt] = Map([])
  let font_sizes : Map[Int, UInt] = Map([])
  let authors : Map[String, UInt] = Map([])
  let sources : Map[String, UInt] = Map([])
  for r in kept {
    inc_int(placements, r.placement)
    let hex = "#" + @model.format_hex6(r.color_rgb & 0xFFFFFFU)
    inc_string(colors, hex)
    inc_int(font_sizes, r.font_size)
    if r.author.length() > 0 {
      inc_string(authors, r.author)
    }
    if r.source_tag.length() > 0 {
      inc_string(sources, r.source_tag)
    }
  }
  let placement_items : Array[(Int, UInt)] = []
  for (k, v) in placements {
    placement_items.push((k, v))
  }
  let color_items : Array[(String, UInt)] = []
  for (k, v) in colors {
    color_items.push((k, v))
  }
  let size_items : Array[(Int, UInt)] = []
  for (k, v) in font_sizes {
    size_items.push((k, v))
  }
  let author_items : Array[(String, UInt)] = []
  for (k, v) in authors {
    author_items.push((k, v))
  }
  let source_items : Array[(String, UInt)] = []
  for (k, v) in sources {
    source_items.push((k, v))
  }
  let buf = Buffer(capacity=512)
  write_count_header(buf, total, filtered)
  write_numeric_dist(buf, "placements", placement_items, top_n, min_count)
  write_string_dist(buf, "colors", color_items, top_n, min_count)
  write_numeric_dist(buf, "font_sizes", size_items, top_n, min_count)
  write_string_dist(buf, "authors", author_items, top_n, min_count)
  write_string_dist(buf, "sources", source_items, top_n, min_count)
  write_algorithm_tail(buf)
  buf.write_byte(b'}')
  Ok(@model.decode_utf8_lossy(buf.to_bytes(), 0, buf.to_bytes().length()))
}
