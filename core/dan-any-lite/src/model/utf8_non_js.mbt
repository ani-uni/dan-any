///|
pub fn decode_utf8_lossy(b : Bytes, s : Int32, e : Int32) -> String {
  if s < 0 || e <= s || e > b.length() {
    return ""
  }
  @utf8.decode(b[s:e]) catch {
    _ => @utf8.decode_lossy(b[s:e])
  }
}
