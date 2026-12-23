// Semantic Digest v1（计划 §5.4，2026-11-28 P2 冻结）。
//
// 规范输入编码（dan-any:content:v1）—— 自定义确定性字节布局，跨语言必须复刻一致：
//
//   BEGIN: utf8("dan-any:content:v1") ++ 0x00
//   字段按固定顺序编码；每字段前置 1 字节 tag；optional/message 字段先编码
//   presence 字节（0x00=未设置，0x01=已设置）：
//     0x01 time.position_ms : u32_be（非 optional，总有值）
//     0x02 time.duration_ms : presence | u32_be
//     0x03 author           : presence | u32_be domain_len ++ domain ++ u32_be id_len ++ id
//     0x04 placement        : u32_be（enum 数值，UNSPECIFIED=0）
//     0x05 font.size_px     : presence | u32_be
//     0x06 font.color_argb  : presence | u32_be
//     0x07 font.opacity     : presence | u32_be
//     0x08 font.bold        : presence | 0x00/0x01
//     0x09 tags             : u32_be count ++ 升序去重 tag 值 u32_be*
//     0x0A content          : u32_be kind(1=text,2=rich,3=native) ++ payload
//         1 text : u32_be len ++ utf8
//         2 rich : u32_be block_count ++ block*
//             block text : 0x01 ++ u32_be len ++ utf8
//             block image: 0x02 ++ u32_be uri_len ++ uri ++ presence(width)|u32_be
//                          ++ presence(height)|u32_be ++ presence(digest)|u32_be alg_len
//                          ++ alg ++ u32_be digest_len ++ value
//         3 native: u32_be len ++ 原始字节
//     0x0B send_time        : presence | i64_be seconds ++ i32_be nanos
//     0x0C gradient         : presence | (u32_be stop_count ++ stop*
//                              ++ presence(angle)|u32_be)
//                             stop = u32_be color_argb ++ presence(position)|u32_be
//   END: 0x00 0xFF
//
// digest = sha256(canonical_bytes)；content_digest.algorithm = "sha256"。
// 参与：time/author/appearance/tags/content/send_time（发送者语义）。
// 不参与：record id、content_digest 本身、OriginRecord 全部、WeightSignal 全部
//         （来源、导入时间、weight 均不影响 digest——计划 §9 P2 验收）。

///|
/// 语义 digest 用途前缀
const CONTENT_DIGEST_PREFIX : String = "dan-any:content:v1"

///|
/// 计算标准弹幕语义体的 v1 语义摘要，并构造 Digest 消息。
pub fn semantic_digest(d : @v3.Danmaku) -> @v3.Digest {
  {
    algorithm: "sha256",
    value: Bytes::from_array(@crypto.sha256(semantic_digest_raw(d))),
  }
}

let digest_scratch_buf : Buffer = Buffer(capacity=256)

///|
/// 规范输入字节（conformance 用：TS 侧按同一 spec 重建并比对 sha256）
pub fn semantic_digest_raw(d : @v3.Danmaku) -> Bytes {
  let buf = digest_scratch_buf
  buf.reset()
  buf.write_string_utf8(CONTENT_DIGEST_PREFIX)
  buf.write_byte(b'\x00')
  // 0x01 time.position_ms
  buf.write_byte(b'\x01')
  match d.time {
    Some(t) => write_u32_be(buf, t.position_ms)
    None => write_u32_be(buf, 0U)
  }
  // 0x02 time.duration_ms
  buf.write_byte(b'\x02')
  match d.time {
    Some(t) =>
      match t.duration_ms {
        Some(v) => {
          buf.write_byte(b'\x01')
          write_u32_be(buf, v)
        }
        None => buf.write_byte(b'\x00')
      }
    None => buf.write_byte(b'\x00')
  }
  // 0x03 author
  buf.write_byte(b'\x03')
  match d.author {
    Some(a) =>
      match a.id {
        Some(id) => {
          buf.write_byte(b'\x01')
          write_str_field(buf, id.domain)
          write_str_field(buf, id.id)
        }
        None => buf.write_byte(b'\x00')
      }
    None => buf.write_byte(b'\x00')
  }
  // 0x04 placement
  buf.write_byte(b'\x04')
  match d.appearance {
    Some(app) => write_u32_be(buf, placement_value(app.placement))
    None => write_u32_be(buf, 0U)
  }
  // 0x05-0x08 font
  let font = match d.appearance {
    Some(app) => app.font
    None => None
  }
  write_opt_u32_field(
    buf,
    b'\x05',
    match font {
      Some(f) => f.size_px
      None => None
    },
  )
  write_opt_u32_field(
    buf,
    b'\x06',
    match font {
      Some(f) => f.color_argb
      None => None
    },
  )
  write_opt_u32_field(
    buf,
    b'\x07',
    match font {
      Some(f) => f.opacity
      None => None
    },
  )
  buf.write_byte(b'\x08')
  let bold = match font {
    Some(f) => f.bold
    None => None
  }
  match bold {
    Some(v) => {
      buf.write_byte(b'\x01')
      buf.write_byte(if v { b'\x01' } else { b'\x00' })
    }
    None => buf.write_byte(b'\x00')
  }
  // 0x09 tags：升序去重（小数组插入排序，避免每条记录建 Map）
  buf.write_byte(b'\x09')
  match d.classification {
    Some(c) if c.tags.length() > 0 => {
      if c.tags.length() == 1 {
        write_u32_be(buf, 1U)
        write_u32_be(buf, to_uint_key(c.tags[0]))
      } else {
        let arr : Array[UInt32] = Array(capacity=c.tags.length())
        for t in c.tags {
          let k = to_uint_key(t)
          let mut exists = false
          for x in arr {
            if x == k {
              exists = true
              break
            }
          }
          if !exists {
            arr.push(k)
          }
        }
        arr.sort()
        write_u32_be(buf, arr.length().reinterpret_as_uint())
        for t in arr {
          write_u32_be(buf, t)
        }
      }
    }
    _ => write_u32_be(buf, 0U)
  }
  // 0x0A content
  buf.write_byte(b'\x0A')
  match d.content {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::Text(text) => {
          write_u32_be(buf, 1U)
          write_bytes_field(buf, utf8_bytes(text))
        }
        @v3.DanmakuContent_Body::RichText(rt) => {
          write_u32_be(buf, 2U)
          write_u32_be(buf, rt.blocks.length().reinterpret_as_uint())
          for block in rt.blocks {
            match block.block {
              @v3.RichTextBlock_Block::Text(text) => {
                buf.write_byte(b'\x01')
                write_bytes_field(buf, utf8_bytes(text))
              }
              @v3.RichTextBlock_Block::NotSet => write_u32_be(buf, 0U)
            }
          }
        }
        @v3.DanmakuContent_Body::Native(data) => {
          write_u32_be(buf, 3U)
          write_bytes_field(buf, data)
        }
        @v3.DanmakuContent_Body::NotSet => write_u32_be(buf, 0U)
      }
    None => write_u32_be(buf, 0U)
  }
  // 0x0B send_time
  buf.write_byte(b'\x0B')
  match d.send_time {
    Some(ts) => {
      buf.write_byte(b'\x01')
      write_i64_be(buf, ts.seconds)
      write_i32_be(buf, ts.nanos)
    }
    None => buf.write_byte(b'\x00')
  }
  // 0x0C gradient（与其他 optional 字段同构：总是写 tag + presence）
  buf.write_byte(b'\x0C')
  let gradient = match font {
    Some(f) => f.gradient
    None => None
  }
  match gradient {
    Some(g) => {
      buf.write_byte(b'\x01')
      write_u32_be(buf, g.stops.length().reinterpret_as_uint())
      for stop in g.stops {
        write_u32_be(buf, stop.color_argb)
        write_opt_u32(buf, stop.position_permille)
      }
      write_opt_u32(buf, g.angle_deg)
    }
    None => buf.write_byte(b'\x00')
  }
  // END
  buf.write_byte(b'\x00')
  buf.write_byte(b'\xFF')
  buf.to_bytes()
}

///|
/// Tag 枚举 → 数值 key（用于排序）
fn to_uint_key(t : @v3.Tag) -> UInt32 {
  t.to_enum().0
}

///|
/// Placement 枚举 → 数值
fn placement_value(p : @v3.Placement) -> UInt32 {
  p.to_enum().0
}

///|
fn write_opt_u32_field(buf : Buffer, tag : Byte, v : UInt32?) -> Unit {
  buf.write_byte(tag)
  write_opt_u32(buf, v)
}

///|
fn write_opt_u32(buf : Buffer, v : UInt32?) -> Unit {
  match v {
    Some(x) => {
      buf.write_byte(b'\x01')
      write_u32_be(buf, x)
    }
    None => buf.write_byte(b'\x00')
  }
}

///|
fn write_str_field(buf : Buffer, s : String) -> Unit {
  write_bytes_field(buf, utf8_bytes(s))
}

///|
fn write_bytes_field(buf : Buffer, b : Bytes) -> Unit {
  write_u32_be(buf, b.length().reinterpret_as_uint())
  buf.write_bytesview(b)
}

///|
fn utf8_bytes(s : String) -> Bytes {
  let tmp : Buffer = Buffer()
  tmp.write_string_utf8(s)
  tmp.to_bytes()
}

///|
fn write_u32_be(buf : Buffer, v : UInt32) -> Unit {
  buf.write_byte(((v >> 24) & 0xFF).reinterpret_as_int().to_byte())
  buf.write_byte(((v >> 16) & 0xFF).reinterpret_as_int().to_byte())
  buf.write_byte(((v >> 8) & 0xFF).reinterpret_as_int().to_byte())
  buf.write_byte((v & 0xFF).reinterpret_as_int().to_byte())
}

///|
fn write_i32_be(buf : Buffer, v : Int32) -> Unit {
  write_u32_be(buf, v.reinterpret_as_uint())
}

///|
fn write_i64_be(buf : Buffer, v : Int64) -> Unit {
  let u = v.reinterpret_as_uint64()
  for shift in [56, 48, 40, 32, 24, 16, 8, 0] {
    buf.write_byte(((u >> shift) & 0xFF).to_int().to_byte())
  }
}

///|
/// Blob Digest：对原始字节计算 SHA-256 并构造 Digest 消息（计划 §9 P2）
pub fn blob_digest(bytes : Bytes) -> @v3.Digest {
  { algorithm: "sha256", value: Bytes::from_array(@crypto.sha256(bytes)), }
}

///|
/// 校验原始字节与期望摘要一致（"URI 是位置不是身份"的读取侧检查，计划 §3）
pub fn verify_blob(bytes : Bytes, expected : @v3.Digest) -> Bool {
  if expected.algorithm != "sha256" {
    return false
  }
  Bytes::from_array(@crypto.sha256(bytes)) == expected.value
}

///|
/// 字节级语义摘要：输入序列化的 dan_any.v3.Danmaku，输出序列化的 dan_any.v3.Digest。
pub fn semantic_digest_bytes(danmaku_bytes : Bytes) -> Bytes {
  let dm = @v3.Danmaku::read(@lib.BytesReader::from_bytes(danmaku_bytes)) catch {
    _ => return Bytes::make(0, b'\x00')
  }
  let digest = semantic_digest(dm)
  let buf : @buffer.Buffer = Buffer()
  digest.write(buf) catch {
    _ => return Bytes::make(0, b'\x00')
  }
  buf.to_bytes()
}

///|
/// 字节级批量摘要补齐：输入序列化的 DanmakuBundle，按每条记录的 data 重算并写回 content_digest。
pub fn fill_bundle_digests_bytes(bundle_bytes : Bytes) -> Bytes {
  let bundle = @v3.DanmakuBundle::read(
    @lib.BytesReader::from_bytes(bundle_bytes),
  ) catch {
    _ => return Bytes::make(0, b'\x00')
  }
  let records : Array[@v3.DanmakuRecord] = []
  for r in bundle.records {
    match r.data {
      Some(d) => records.push({ ..r, content_digest: Some(semantic_digest(d)) })
      None => records.push(r)
    }
  }
  let updated : @v3.DanmakuBundle = { ..bundle, records }
  let buf : @buffer.Buffer = Buffer()
  updated.write(buf) catch {
    _ => return Bytes::make(0, b'\x00')
  }
  buf.to_bytes()
}
