extern "js" fn js_decode_utf8_slice(
  b : Bytes,
  s : Int32,
  e : Int32,
) -> String =
  #| (b, s, e) => (globalThis.__danAnyLiteDec ??= new TextDecoder()).decode(b.subarray(s, e))

///|
pub fn decode_utf8_lossy(b : Bytes, s : Int32, e : Int32) -> String {
  if s < 0 || e <= s || e > b.length() {
    return ""
  }
  js_decode_utf8_slice(b, s, e)
}
