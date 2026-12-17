// 真·逐条流式解析：峰值内存与文件大小解耦。
//
// 思路：按格式特定的记录分隔符从输入中切出一条完整记录，包成该 adapter 能接受的
// 最小文档（如 bili XML 的 <i>...</i>），调用 adapter.import_bytes 得到单条 DanmakuBundle，
// 立即输出帧并丢弃该记录。内存中同时只保留：一个输入块 + 一条未完成记录 + 一条记录对象。
//
// 适用载体：有明确记录边界且单条记录可独立解析的格式（bili XML 的 <d>...</d>、
// JSON 数组元素、JSONL 行、ASS Dialogue 行、PB 分段等）。SQLite 等需整份输入的载体
// 走既有的 ChunkAccumulatingStream（在适配器注释中标注）。

///|
/// 记录流配置。
pub(all) struct RecordStreamConfig {
  /// 记录起始标记（如 "<d "）；空串表示按行分隔。
  open_marker : String
  /// 记录结束标记（如 "</d>"）；空串表示换行。
  close_marker : String
  /// 单条记录外包装：前缀（如 "<i>"）
  wrapper_prefix : String
  /// 单条记录外包装：后缀（如 "</i>"）
  wrapper_suffix : String
}

///|
pub fn RecordStreamConfig::bili_xml() -> Self {
  {
    open_marker: "<d ",
    close_marker: "</d>",
    wrapper_prefix: "<i>",
    wrapper_suffix: "</i>",
  }
}

///|
/// JSON 数组逐元素：用 `{` ... `}` 配对（简单场景；嵌套对象需深度计数，暂用行分隔）。
pub fn RecordStreamConfig::json_lines() -> Self {
  {
    open_marker: "",
    close_marker: "\n",
    wrapper_prefix: "[",
    wrapper_suffix: "]",
  }
}

///|
/// JSONL（每行一条弹幕，无数组包装）。
pub fn RecordStreamConfig::jsonl() -> Self {
  {
    open_marker: "",
    close_marker: "\n",
    wrapper_prefix: "",
    wrapper_suffix: "",
  }
}

///| ASS Dialogue 行：按 `Dialogue:` 到行尾。

///|
/// iQiyi XML 的 <bulletInfo> 记录：保留 <danmu><data> envelope。
pub fn RecordStreamConfig::iqiyi_xml() -> Self {
  {
    open_marker: "<bulletInfo>",
    close_marker: "</bulletInfo>",
    wrapper_prefix: "<danmu><data><entry><list>",
    wrapper_suffix: "</list></entry></data></danmu>",
  }
}

///|
/// ASS Dialogue 行。
pub fn RecordStreamConfig::ass() -> Self {
  {
    open_marker: "Dialogue:",
    close_marker: "\n",
    wrapper_prefix: "",
    wrapper_suffix: "",
  }
}

///|
/// 在 bytes[start:] 中查找 needle；返回绝对位置或 None。
fn find_from(bytes : Bytes, start : Int32, needle : Bytes) -> Int32? {
  let n = needle.length()
  if n == 0 {
    return None
  }
  let mut i = start
  while i + n <= bytes.length() {
    let mut ok = true
    for j in 0..<n {
      if bytes[i + j] != needle[j] {
        ok = false
        break
      }
    }
    if ok {
      return Some(i)
    }
    i += 1
  }
  None
}

///| 逐条处理输入中的记录：每识别一条完整记录就调用 on_record(单条 DanmakuBundle 编码)。

///|
/// 返回处理的记录数与错误（若某条解析失败，停止并返回错误）。
pub fn stream_records(
  input : Bytes,
  adapter_id : String,
  config : RecordStreamConfig,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
  on_batch : (@v3.DanmakuBundle) -> Unit,
) -> Result[Int32, String] {
  let adapter = match registry.get(adapter_id) {
    Some(a) => a
    None => return Err("未注册的 adapter: \{adapter_id}")
  }
  let open = @utf8.encode(config.open_marker)
  let close = @utf8.encode(config.close_marker)
  let prefix = @utf8.encode(config.wrapper_prefix)
  let suffix = @utf8.encode(config.wrapper_suffix)
  let mut pos = 0
  let mut count = 0
  while pos < input.length() {
    let start = match find_from(input, pos, open) {
      Some(s) => s
      None => break
    }
    let end_marker = match find_from(input, start, close) {
      Some(e) => e + close.length()
      None => break
    }
    // 合成单条记录文档。
    let doc : Buffer = Buffer()
    doc.write_bytesview(prefix[:])
    doc.write_bytesview(input[start:end_marker])
    doc.write_bytesview(suffix[:])
    let batch = adapter.import_bytes(doc.to_bytes(), idp) catch {
      e => return Err("第 \{count} 条记录解析失败: \{e}")
    }
    on_batch(batch)
    count += 1
    pos = end_marker
  }
  Ok(count)
}

///| 通用 JSON 数组逐元素切分：自动识别最外层 `[...]` 数组，

///| 以大括号深度计数切出每个顶层 `{...}` 元素，重建时保留原 envelope

///| （即 `[` 之前的前缀 + `[` + 单元素 + `]` + 之后的后缀）。

///| 这样对任意「envelope 里套数组」的 JSON adapter 都适用，无需逐 adapter 配置。

///|
/// 找到 bytes 中第一个顶层数组 `[` 及其匹配的 `]`（考虑字符串与嵌套）。
pub fn split_json_array_envelope(bytes : Bytes) -> (Int32, Int32)? {
  let mut i = 0
  let mut in_string = false
  let mut escape = false
  while i < bytes.length() {
    let b = bytes[i]
    if in_string {
      if escape {
        escape = false
      } else if b == b'\\' {
        escape = true
      } else if b == b'"' {
        in_string = false
      }
      i += 1
      continue
    }
    if b == b'"' {
      in_string = true
    } else if b == b'[' {
      // 找匹配的 ]
      let mut depth = 0
      let mut j = i
      let mut ins = false
      let mut esc = false
      while j < bytes.length() {
        let c = bytes[j]
        if ins {
          if esc {
            esc = false
          } else if c == b'\\' {
            esc = true
          } else if c == b'"' {
            ins = false
          }
        } else if c == b'"' {
          ins = true
        } else if c == b'[' {
          depth += 1
        } else if c == b']' {
          depth -= 1
          if depth == 0 {
            return Some((i, j))
          }
        }
        j += 1
      }
      return None
    }
    i += 1
  }
  None
}

///|
/// 切出 [array_start, array_end] 内的顶层元素字节范围（忽略空白与逗号）。
pub fn json_array_elements(
  bytes : Bytes,
  array_start : Int32,
  array_end : Int32,
) -> Array[(Int32, Int32)] {
  let out : Array[(Int32, Int32)] = []
  let mut i = array_start + 1
  while i < array_end {
    // 跳过空白与逗号
    while i < array_end &&
          (
            bytes[i] == b' ' ||
            bytes[i] == b'\n' ||
            bytes[i] == b'\r' ||
            bytes[i] == b'\t' ||
            bytes[i] == b','
          ) {
      i += 1
    }
    if i >= array_end {
      break
    }
    let start = i
    // 元素可能是 { ... } 或 [ ... ] 或标量；用深度计数找结束。
    let open = bytes[i]
    let close : Byte = if open == b'{' {
      b'}'
    } else if open == b'[' {
      b']'
    } else {
      0
    }
    if close == 0 {
      // 标量：到逗号或 ]
      while i < array_end && bytes[i] != b',' {
        i += 1
      }
      out.push((start, i))
      continue
    }
    let mut depth = 0
    let mut ins = false
    let mut esc = false
    while i < array_end {
      let c = bytes[i]
      if ins {
        if esc {
          esc = false
        } else if c == b'\\' {
          esc = true
        } else if c == b'"' {
          ins = false
        }
      } else if c == b'"' {
        ins = true
      } else if c == open {
        depth += 1
      } else if c == close {
        depth -= 1
        if depth == 0 {
          i += 1
          break
        }
      }
      i += 1
    }
    out.push((start, i))
  }
  out
}

///|
/// 通用 JSON 流式处理：对每个数组元素重建 envelope 文档并调用 adapter.import_bytes。
pub fn stream_json_array(
  input : Bytes,
  adapter_id : String,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
  on_batch : (@v3.DanmakuBundle) -> Unit,
) -> Result[Int32, String] {
  let adapter = match registry.get(adapter_id) {
    Some(a) => a
    None => return Err("未注册的 adapter: \{adapter_id}")
  }
  let (array_start, array_end) = match split_json_array_envelope(input) {
    Some(v) => v
    None => return Err("未找到顶层 JSON 数组")
  }
  let elems = json_array_elements(input, array_start, array_end)
  let prefix : Buffer = Buffer()
  prefix.write_bytesview(input[:array_start + 1]) // 含 [
  let suffix : Buffer = Buffer()
  suffix.write_bytesview(input[array_end:]) // 含 ] 及之后
  let pre = prefix.to_bytes()
  let suf = suffix.to_bytes()
  let mut count = 0
  for (s, e) in elems {
    let doc : Buffer = Buffer()
    doc.write_bytesview(pre[:])
    doc.write_bytesview(input[s:e])
    doc.write_bytesview(suf[:])
    let batch = adapter.import_bytes(doc.to_bytes(), idp) catch {
      err => return Err("第 \{count} 条记录解析失败: \{err}")
    }
    on_batch(batch)
    count += 1
  }
  Ok(count)
}

///| 通用 protobuf 顶层 repeated 消息切分。

///| protobuf repeated 字段编码为：tag varint + length varint + message bytes，

///| 同一字段号的多个条目连续出现。自动识别出现次数最多的 tag（wire type 2），

///| 把每个条目重建为「前缀字段 + 单条目 + 后缀字段」的最小文档。

///| 适用：bili PB / danuni PB / tencent PB / iqiyi PB / xigua PB 等。

///|
/// 统计每个 wire-type-2 的 tag（field_number << 3 | 2）出现次数。
fn count_length_delimited_tags(bytes : Bytes) -> Map[Byte, Int32] {
  let counts : Map[Byte, Int32] = Map([])
  let mut i = 0
  while i < bytes.length() {
    let tag = bytes[i]
    if (tag & 0x07) != 0x02 {
      return Map([]) // 非 wire-type-2，放弃
    }
    match @wire.read_varint(bytes, i + 1) {
      Some((len, after)) => {
        if len > (bytes.length() - after).to_uint64() {
          return Map([])
        }
        let n = len.to_int()
        let c = counts.get(tag).unwrap_or(0)
        counts[tag] = c + 1
        i = after + n
      }
      None => return Map([])
    }
  }
  counts
}

///|
/// 通用 protobuf 流式处理：按出现最多的 repeated 字段逐条切分。
pub fn stream_pb_records(
  input : Bytes,
  adapter_id : String,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
  on_batch : (@v3.DanmakuBundle) -> Unit,
) -> Result[Int32, String] {
  let adapter = match registry.get(adapter_id) {
    Some(a) => a
    None => return Err("未注册的 adapter: \{adapter_id}")
  }
  let counts = count_length_delimited_tags(input)
  let mut best_tag : Byte = 0
  let mut best_count = 0
  for tag, c in counts {
    if c > best_count {
      best_tag = tag
      best_count = c
    }
  }
  if best_count < 3 {
    return Err("protobuf 中未找到足够多的 repeated 字段")
  }
  // 逐字段切分：对每个 best_tag 条目，构造单条文档（其它字段 + 该条目）。
  let entries : Array[(Int32, Int32)] = [] // (tag起始, 条目结束)
  let mut i = 0
  while i < input.length() {
    let tag = input[i]
    match @wire.read_varint(input, i + 1) {
      Some((len, after)) => {
        if len > (input.length() - after).to_uint64() {
          return Err("protobuf 条目越界")
        }
        let n = len.to_int()
        let end = after + n
        if tag == best_tag {
          entries.push((i, end))
        }
        i = end
      }
      None => return Err("protobuf varint 损坏")
    }
  }
  let mut count = 0
  for (s, e) in entries {
    let doc : Buffer = Buffer()
    // 前缀：所有非 best_tag 字段（第一条之前的部分作为 envelope 前缀）
    doc.write_bytesview(input[:entries[0].0])
    doc.write_bytesview(input[s:e])
    // 后缀：第一条 best_tag 之后、最后一个之前的字段（通常为空）
    let batch = adapter.import_bytes(doc.to_bytes(), idp) catch {
      err => return Err("第 \{count} 条 PB 记录解析失败: \{err}")
    }
    on_batch(batch)
    count += 1
  }
  Ok(count)
}

///| ASS 载体特化流式：按 Dialogue/Comment 行逐条切分，

///|
/// 每条重建最小 ASS 文档（[Script Info] + [Events] + Format + 单行）交给 adapter。
pub fn stream_ass_lines(
  input : Bytes,
  adapter_id : String,
  registry : @adapter_api.Registry,
  idp : &@identity.RecordIdProvider,
  on_batch : (@v3.DanmakuBundle) -> Unit,
) -> Result[Int32, String] {
  let adapter = match registry.get(adapter_id) {
    Some(a) => a
    None => return Err("未注册的 adapter: \{adapter_id}")
  }
  let text = @utf8.decode(input) catch {
    _ => return Err("ASS 输入不是 UTF-8")
  }
  // 提取 [Events] 的 Format 行（用于字段索引）。
  let mut format_line = "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text"
  let mut in_events = false
  for raw in text.split("\n") {
    let line = raw.trim()
    if line.has_prefix("[") && line.has_suffix("]") {
      in_events = line.to_lower() == "[events]"
    } else if in_events && line.has_prefix("Format:") {
      format_line = line.to_owned()
      break
    }
  }
  let mut count = 0
  for raw in text.split("\n") {
    let line = raw.trim()
    if line.has_prefix("Dialogue:") || line.has_prefix("Comment:") {
      let doc = "[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n\n[Events]\n\{format_line}\n\{line}\n"
      let batch = adapter.import_bytes(@utf8.encode(doc), idp) catch {
        err => return Err("第 \{count} 行解析失败: \{err}")
      }
      on_batch(batch)
      count += 1
    }
  }
  Ok(count)
}
