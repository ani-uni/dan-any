// base16384：v2 ASS raw 兼容编码（7 字节 → 4 个 U+4E00..U+8DFF 字符）。

const BASE16384_OFFSET : UInt = 0x4E00U

const BASE16384_MASK : UInt = 0x3FFFU

///|
pub fn encode_base16384(data : Bytes) -> String {
  let units : Array[UInt] = []
  let mut acc : UInt = 0U
  let mut acc_bits = 0
  for byte in data {
    acc = (acc << 8) | byte.to_int().reinterpret_as_uint()
    acc_bits += 8
    while acc_bits >= 14 {
      acc_bits -= 14
      units.push((acc >> acc_bits) & BASE16384_MASK)
    }
  }
  if acc_bits > 0 {
    units.push((acc << (14 - acc_bits)) & BASE16384_MASK)
  }
  let chars : Array[Char] = []
  for unit in units {
    chars.push((unit + BASE16384_OFFSET).reinterpret_as_int().unsafe_to_char())
  }
  let residue = (data.length() % 7).reinterpret_as_uint()
  chars.push((0x3D00U + residue).reinterpret_as_int().unsafe_to_char())
  String::from_array(chars)
}

///|
pub fn decode_base16384(text : String) -> Bytes? {
  let units : Array[UInt] = []
  for ch in text {
    units.push(ch.to_int().reinterpret_as_uint())
  }
  if units.length() == 0 {
    return None
  }
  let last = units[units.length() - 1]
  if last < 0x3D00U || last > 0x3D07U {
    return None
  }
  let residue_raw = last - 0x3D00U
  let residue = if residue_raw == 0U { 7U } else { residue_raw }
  let data_chars = units.length() - 1
  if data_chars == 0 {
    return Some(Bytes::make(0, b'\x00'))
  }
  let out_len = ((data_chars - 1) / 4) * 7 + residue.reinterpret_as_int()
  let out = Array::make(out_len, b'\x00')
  let mut acc : UInt = 0U
  let mut acc_bits = 0
  let mut out_index = 0
  for i in 0..<data_chars {
    let unit = units[i]
    if unit < BASE16384_OFFSET || unit > 0x8DFFU {
      return None
    }
    acc = (acc << 14) | (unit - BASE16384_OFFSET)
    acc_bits += 14
    while acc_bits >= 8 {
      acc_bits -= 8
      if out_index < out_len {
        out[out_index] = ((acc >> acc_bits) & 0xFFU).reinterpret_as_int().to_byte()
        out_index += 1
      }
    }
  }
  Some(Bytes::from_array(out))
}
