// iQiyi（爱奇艺）弹幕 protobuf wire 扫描器。
//
// 为什么手写 wire 而不只用生成类型：
// - 需要**记录级字节定位**（每条 bulletInfo 在原始段内的 offset/length → ByteRange 保真）。
//   生成类型的 Read 只给出语义值，拿不到原始区间。
// - 需要**原样保留**官方契约未消费的部分（未来服务器加字段时不丢），且导出时能逐个写回。
// - 官方契约（proto/compat/iqiyi/danmu/v1/danmu.proto，取自 Android APK）全部字段是
//   **string**，所以解码只是 varint 读 key + length 取字节 + UTF-8 解码，不需要类型表。
//
// 结构（2026-11-29 实测 326 条 + 官方 Danmu.proto 交叉确认）：
//   Danmu{1 code,2 sum,3 validSum,4 duration,5 ts,6 entry*,7 makeVersion}
//   Entry{1 int, 2 bulletInfo*}
//   BulletInfo{1..73 全部 string（部分缺失）, 17 userInfo, 20 minVersion, 1000/1001 私有}
//   userInfo{1..10}、minVersion{1..4}
//
// 线上原始载体是 brotli 压缩（`.br`）；**解压与格式判别不在适配器内**。

///|
/// wire 上一个字段的原始视图
pub(all) struct PbField {
  /// 字段号
  number : Int
  /// wire type（0=varint 1=fixed64 2=length-delimited 5=fixed32）
  wire : Int
  /// 字段值在原 buffer 内的起始偏移（varint 为值本身，length-delimited 为内容起点）
  value_offset : Int
  /// 字段值的字节长度（varint 为编码长度）
  value_length : Int
  /// length-delimited 的原始字节（其他类型为空）
  bytes : Bytes
  /// varint 数值（其他类型为 0）
  varint : UInt64
}

///|
/// 一条 bulletInfo 的解析结果：语义字段 + 原始区间 + 全字段原样
pub(all) struct PbBullet {
  /// 字段号 → 解码后字符串（含官方未建模的号，原样）
  fields : Map[Int, String]
  /// 字段号 → 原始字节（length-delimited；用于原样回写）
  raw : Map[Int, Bytes]
  /// userInfo 子字段（号 → 字符串）
  user : Map[Int, String]
  /// userInfo 原始字段（号 → 原始字节）
  user_raw : Map[Int, Bytes]
  /// minVersion 子字段（号 → 字符串）
  min_version : Map[Int, String]
  /// 本条 bulletInfo 在输入字节内的起始偏移
  byte_offset : Int
  /// 本条 bulletInfo 的字节长度（含外层 length 前缀？不含；见 parse 实现）
  byte_length : Int
}

///|
/// 解析出的段
pub(all) struct PbSeg {
  mut code : String
  mut sum : String
  mut valid_sum : String
  mut duration : String
  mut ts : String
  mut make_version : String
  /// 每条的 60 秒桶编号（Entry.int，原文）
  mut entry_ints : Array[String]
  bullets : Array[PbBullet]
  /// 每条 bulletInfo 所属的桶编号（与 bullets 等长）
  bullet_entries : Array[String]
  /// 私有字段 1001（产物客户端信息 JSON，可能在任意 bulletInfo 上）
  mut client_json : String?
}

///|
/// 读 varint（LEB128）。越界/过长 → None
fn read_varint(b : Bytes, i : Int) -> (UInt64, Int)? {
  let mut v : UInt64 = 0UL
  let mut shift = 0
  let mut p = i
  while p < b.length() {
    let byte = b[p]
    let low = (byte.to_int() & 0x7F).to_uint64()
    v = v | (low << shift)
    p += 1
    if (byte.to_int() & 0x80) == 0 {
      return Some((v, p))
    }
    shift += 7
    if shift > 63 {
      return None
    }
  }
  None
}

///|
/// 扫描一个消息体内的全部字段（不递归）
pub fn scan_fields(b : Bytes) -> Array[PbField] raise {
  let out : Array[PbField] = []
  let mut i = 0
  let n = b.length()
  while i < n {
    let key = match read_varint(b, i) {
      Some(k) => k
      None =>
        raise @adapter_api.AdapterError::MalformedInput(
          "protobuf varint 不完整（key，偏移 \{i}）",
        )
    }
    let k = key.0
    i = key.1
    let number = (k >> 3).to_int()
    let wire = (k & 7UL).to_int()
    if number == 0 {
      break
    }
    if wire == 0 {
      let v = match read_varint(b, i) {
        Some(x) => x
        None =>
          raise @adapter_api.AdapterError::MalformedInput(
            "protobuf varint 不完整（字段 \{number}）",
          )
      }
      let start = i
      i = v.1
      out.push({
        number,
        wire,
        value_offset: start,
        value_length: i - start,
        bytes: Bytes::from_array([]),
        varint: v.0,
      })
    } else if wire == 1 {
      if i + 8 > n {
        raise @adapter_api.AdapterError::MalformedInput(
          "fixed64 字段截断（字段 \{number}）",
        )
      }
      out.push({
        number,
        wire,
        value_offset: i,
        value_length: 8,
        bytes: Bytes::from_array([]),
        varint: 0UL,
      })
      i += 8
    } else if wire == 2 {
      let len_r = match read_varint(b, i) {
        Some(x) => x
        None =>
          raise @adapter_api.AdapterError::MalformedInput(
            "length 前缀不完整（字段 \{number}）",
          )
      }
      i = len_r.1
      let len = len_r.0.to_int()
      if len < 0 || i + len > n {
        raise @adapter_api.AdapterError::MalformedInput(
          "length-delimited 字段越界（字段 \{number}，len=\{len}）",
        )
      }
      let slice = Bytes::from_array(Array::makei(len, k => b[i + k]))
      out.push({
        number,
        wire,
        value_offset: i,
        value_length: len,
        bytes: slice,
        varint: 0UL,
      })
      i += len
    } else if wire == 5 {
      if i + 4 > n {
        raise @adapter_api.AdapterError::MalformedInput(
          "fixed32 字段截断（字段 \{number}）",
        )
      }
      out.push({
        number,
        wire,
        value_offset: i,
        value_length: 4,
        bytes: Bytes::from_array([]),
        varint: 0UL,
      })
      i += 4
    } else {
      // 3/4（已废弃 group）或非法 wire：停止扫描并保留已解析部分
      break
    }
  }
  out
}

///|
/// length-delimited 字段 → UTF-8 字符串（失败 → ""）
fn fstr(f : PbField) -> String {
  let r : Result[String, Error] = try Ok(@utf8.decode(f.bytes)) catch {
    _ => Ok("")
  }
  match r {
    Ok(s) => s
    Err(_) => ""
  }
}

///|
/// 取某号的字符串值（首个出现）
fn pick(fields : Array[PbField], number : Int) -> String {
  for f in fields {
    if f.number == number {
      if f.wire == 2 {
        return fstr(f)
      } else if f.wire == 0 {
        return f.varint.to_string()
      }
    }
  }
  ""
}

///|
/// 解析 iQiyi 弹幕段（已解压的 protobuf 字节）。
///
/// 记录级 ByteRange 语义：`byte_offset` 指向 bulletInfo **内容**起点
/// （即 length 前缀之后），`byte_length` 为内容长度。这样切片是纯
/// BulletInfo 消息体，可被 protobuf 解析器直接再解析（无需剥前缀）。
pub fn parse_iqiyi_pb(bytes : Bytes) -> PbSeg raise {
  let top = scan_fields(bytes)
  let seg : PbSeg = {
    code: pick(top, 1),
    sum: pick(top, 2),
    valid_sum: pick(top, 3),
    duration: pick(top, 4),
    ts: pick(top, 5),
    make_version: pick(top, 7),
    entry_ints: [],
    bullets: [],
    bullet_entries: [],
    client_json: None,
  }
  for f in top {
    if f.number != 6 || f.wire != 2 {
      continue
    }
    // entry
    let entry = scan_fields(f.bytes)
    let entry_int = pick(entry, 1)
    seg.entry_ints.push(entry_int)
    // bulletInfo 的绝对偏移需要换算：entry.bytes 是顶层 bytes 的一个切片，
    // 而 PbField 只记录相对 entry.bytes 的偏移。这里用两段偏移相加还原。
    for bf in entry {
      if bf.number != 2 || bf.wire != 2 {
        continue
      }
      let inner = scan_fields(bf.bytes)
      let fields : Map[Int, String] = Map::new()
      let raw : Map[Int, Bytes] = Map::new()
      let user : Map[Int, String] = Map::new()
      let user_raw : Map[Int, Bytes] = Map::new()
      let min_version : Map[Int, String] = Map::new()
      for x in inner {
        if x.number == 17 && x.wire == 2 {
          for uf in scan_fields(x.bytes) {
            if uf.wire == 2 {
              user[uf.number] = fstr(uf)
              user_raw[uf.number] = uf.bytes
            } else if uf.wire == 0 {
              user[uf.number] = uf.varint.to_string()
            }
          }
        }
        if x.number == 20 && x.wire == 2 {
          for mf in scan_fields(x.bytes) {
            if mf.wire == 2 {
              min_version[mf.number] = fstr(mf)
            }
          }
        }
        if x.number == 1001 && x.wire == 2 {
          seg.client_json = Some(fstr(x))
        }
        if x.wire == 2 {
          fields[x.number] = fstr(x)
          raw[x.number] = x.bytes
        } else if x.wire == 0 {
          fields[x.number] = x.varint.to_string()
        }
      }
      // 绝对偏移：顶层字段 f 的内容起点 + entry 内字段 bf 的内容起点
      let abs_offset = f.value_offset + bf.value_offset
      seg.bullets.push({
        fields,
        raw,
        user,
        user_raw,
        min_version,
        byte_offset: abs_offset,
        byte_length: bf.value_length,
      })
      seg.bullet_entries.push(entry_int)
    }
  }
  seg
}

///|
/// 按字段号取字符串
pub fn pbf(b : PbBullet, number : Int) -> String {
  match b.fields.get(number) {
    Some(v) => v
    None => ""
  }
}

///|
/// 按字段号取 userInfo 字符串
pub fn pbu(b : PbBullet, number : Int) -> String {
  match b.user.get(number) {
    Some(v) => v
    None => ""
  }
}

// ---------------------------------------------------------------------------
// 编码（导出用）：只有 length-delimited string 字段 + 嵌套消息
// ---------------------------------------------------------------------------

///|
/// 写 varint
pub fn write_varint(out : @buffer.Buffer, v : UInt64) -> Unit {
  let mut x = v
  while x >= 0x80UL {
    out.write_byte(((x & 0x7FUL).to_int() | 0x80).to_byte())
    x = x >> 7
  }
  out.write_byte(x.to_int().to_byte())
}

///|
/// 写 length-delimited 字段
pub fn write_bytes_field(out : @buffer.Buffer, number : Int, data : Bytes) -> Unit {
  write_varint(out, (((number << 3) | 2)).to_uint64())
  write_varint(out, data.length().to_uint64())
  out.write_bytes(data)
}

///|
/// 写 string 字段
pub fn write_string_field(out : @buffer.Buffer, number : Int, value : String) -> Unit {
  write_bytes_field(out, number, @utf8.encode(value))
}