// Fast zero-DOM format detector covering all 38 dan-any adapters.

///|
fn probe_slice(b : Bytes, limit : Int32) -> Bytes {
  if b.length() <= limit {
    b
  } else {
    b[:limit].to_owned()
  }
}

///|
pub fn detect_lite(
  b : Bytes,
  filename : String,
  _content_type : String,
) -> String {
  let n = b.length()
  if n == 0 {
    return ""
  }
  // 1. SQLite magic
  if n >= 16 &&
    b[0] == b'S' &&
    b[1] == b'Q' &&
    b[2] == b'L' &&
    b[3] == b'i' &&
    b[4] == b't' &&
    b[5] == b'e' &&
    b[15] == b'\x00' {
    return "dan_any.adapter.animeko-sqlite"
  }
  // Skip UTF-8 BOM + leading whitespace
  let mut i = 0
  if n >= 3 && b[0] == b'\xEF' && b[1] == b'\xBB' && b[2] == b'\xBF' {
    i = 3
  }
  i = @scan.skip_ws(b, i, n)
  if i >= n {
    return ""
  }
  let head = probe_slice(b, 8192)
  let first = b[i]
  // 2. XML formats
  if first == b'<' {
    if @model.bytes_contains_ascii(head, "<danmu") ||
      @model.bytes_contains_ascii(head, "<bulletInfo") {
      return "dan_any.adapter.iqiyi-xml"
    }
    if @model.bytes_contains_ascii(head, "<chatserver>") ||
      @model.bytes_contains_ascii(head, "<chatid>") {
      return "dan_any.adapter.bili-xml"
    }
    // Distinguish tucao (5-seg p) vs bili (6-9-seg p)
    let mut k = i
    while k + 5 < head.length() {
      if head[k] == b'<' &&
        head[k + 1] == b'd' &&
        (head[k + 2] == b' ' || head[k + 2] == b'\t') {
        let mut gt = k + 3
        while gt < head.length() && head[gt] != b'>' {
          gt += 1
        }
        let (ps, pe) = @scan.xml_find_attr(head, k + 2, gt, "p")
        if ps >= 0 && pe > ps {
          let mut commas = 0
          for c in ps..<pe {
            if head[c] == b',' {
              commas += 1
            }
          }
          return if commas == 4 {
            "dan_any.adapter.tucao-xml"
          } else {
            "dan_any.adapter.bili-xml"
          }
        }
        break
      }
      k += 1
    }
    if @model.bytes_contains_ascii(head, "<i>") {
      return "dan_any.adapter.bili-xml"
    }
  }
  // 3. ASS subtitle
  if @model.bytes_contains_ascii(head, "[Script Info]") ||
    @model.bytes_contains_ascii(head, "[Events]") {
    return "dan_any.adapter.generic-ass"
  }
  // 4. JSON / JSONP formats
  let is_json_like = first == b'{' ||
    first == b'[' ||
    @model.bytes_contains_ascii(head, "({")
  if is_json_like {
    if @model.bytes_contains_ascii(head, "\"barrage_list\"") ||
      @model.bytes_contains_ascii(head, "\"segment_index\"") {
      return "dan_any.adapter.tencent-json"
    }
    if @model.bytes_contains_ascii(head, "\"danmuku\"") &&
      @model.bytes_contains_ascii(head, "\"danum\"") {
      return "dan_any.adapter.vod-json"
    }
    if @model.bytes_contains_ascii(head, "\"comments\"") {
      if @model.bytes_contains_ascii(head, "\"dfopt\"") ||
        @model.bytes_contains_ascii(head, "\"info\"") {
        return "dan_any.adapter.sohu-json"
      }
      return "dan_any.adapter.ddplay-json"
    }
    if @model.bytes_contains_ascii(head, "\"danmus\"") {
      return "dan_any.adapter.hanjutv-json"
    }
    if @model.bytes_contains_ascii(head, "\"old_barrages\"") ||
      @model.bytes_contains_ascii(head, "\"new_barrages\"") {
      return "dan_any.adapter.lanerc-json"
    }
    if @model.bytes_contains_ascii(head, "\"danmakuList\"") ||
      @model.bytes_contains_ascii(head, "\"danmakuInfo\"") {
      return "dan_any.adapter.animeko-json"
    }
    if @model.bytes_contains_ascii(head, "\"barrageList\"") ||
      @model.bytes_contains_ascii(head, "\"barrageUuid\"") {
      return "dan_any.adapter.maiduidui-json"
    }
    if @model.bytes_contains_ascii(head, "\"v2_up_count\"") ||
      @model.bytes_contains_ascii(head, "\"v2_position\"") ||
      @model.bytes_contains_ascii(head, "\"v2_color\"") {
      return "dan_any.adapter.mgtv-json"
    }
    if @model.bytes_contains_ascii(head, "\"commentId\"") &&
      @model.bytes_contains_ascii(head, "\"playtime\"") {
      return "dan_any.adapter.migu-json"
    }
    if @model.bytes_contains_ascii(head, "\"danmuList\"") ||
      (
        @model.bytes_contains_ascii(head, "\"d\"") &&
        @model.bytes_contains_ascii(head, "\"p\"") &&
        !@model.bytes_contains_ascii(head, "\"m\"")
      ) {
      return "dan_any.adapter.renren-json"
    }
    if @model.bytes_contains_ascii(head, "\"contxt\"") &&
      @model.bytes_contains_ascii(head, "\"second\"") {
      return "dan_any.adapter.aiyifan-json"
    }
    if @model.bytes_contains_ascii(head, "\"data_list\"") &&
      @model.bytes_contains_ascii(head, "\"danmaku_position_type\"") {
      return "dan_any.adapter.hongguo-json"
    }
    if @model.bytes_contains_ascii(head, "\"offset_time_ms\"") ||
      (
        @model.bytes_contains_ascii(head, "\"isSuccess\"") &&
        @model.bytes_contains_ascii(head, "\"items\"")
      ) {
      return "dan_any.adapter.hongguo-json"
    }
    if @model.bytes_contains_ascii(head, "\"base_resp\"") &&
      (
        @model.bytes_contains_ascii(head, "\"danmaku_id\"") ||
        @model.bytes_contains_ascii(head, "\"data\"")
      ) {
      return "dan_any.adapter.xigua-json"
    }
    if @model.bytes_contains_ascii(head, "\"danmu\"") &&
      @model.bytes_contains_ascii(head, "\"totalCount\"") {
      return "dan_any.adapter.baha-json"
    }
    if @model.bytes_contains_ascii(head, "\"playat\"") ||
      @model.bytes_contains_ascii(head, "\"propertis\"") {
      return "dan_any.adapter.youku-json"
    }
    if @model.bytes_contains_ascii(head, "\"addtime\"") &&
      @model.bytes_contains_ascii(head, "\"txt\"") {
      return "dan_any.adapter.leshi-json"
    }
    if @model.bytes_contains_ascii(head, "\"poolKey\"") ||
      (
        @model.bytes_contains_ascii(head, "\"fontSize\"") &&
        @model.bytes_contains_ascii(head, "\"list\"")
      ) {
      return "dan_any.adapter.dongmanguo-json"
    }
    if @model.bytes_contains_ascii(head, "\"time\"") &&
      @model.bytes_contains_ascii(head, "\"list\"") &&
      @model.bytes_contains_ascii(head, "\"content\"") &&
      @model.bytes_contains_ascii(head, "\"color\"") {
      return "dan_any.adapter.jcy-json"
    }
    if @model.bytes_contains_ascii(head, "\"id_str\"") &&
      @model.bytes_contains_ascii(head, "\"msg\"") &&
      @model.bytes_contains_ascii(head, "\"progress\"") {
      return "dan_any.adapter.bili-json-up"
    }
    if @model.bytes_contains_ascii(head, "\"DMID\"") ||
      @model.bytes_contains_ascii(head, "\"SOID\"") {
      return "dan_any.adapter.danuni-v2-json"
    }
    if @model.bytes_contains_ascii(head, "\"records\"") &&
      @model.bytes_contains_ascii(head, "\"code\"") {
      return "dan_any.adapter.5dm-json"
    }
    if @model.bytes_contains_ascii(head, "\"danmuku\"") {
      return "dan_any.adapter.artplayer-json"
    }
    if @model.bytes_contains_ascii(head, "\"code\"") &&
      @model.bytes_contains_ascii(head, "\"data\"") {
      return "dan_any.adapter.dplayer-json"
    }
    if first == b'[' && @model.bytes_contains_ascii(head, "\"text\"") {
      return "dan_any.adapter.artplayer-json"
    }
  }
  // 5. Delimited hint or Protobuf binary signatures
  let fname_low = filename.to_lower()
  if fname_low.has_suffix(".csv") ||
    fname_low.has_suffix(".tsv") ||
    fname_low.has_suffix(".txt") {
    if looks_like_delimited(head) {
      return "dan_any.adapter.generic-delimited"
    }
  }
  // Never misclassify recognized JSON/XML container starts as binary PB or delimited text
  if first == b'{' || first == b'[' || first == b'<' {
    return ""
  }
  // Check iQIYI PB (field 1 wire-type 2 string "A00000": 0x0a 0x06 "A00000")
  if n >= 8 &&
    b[0] == b'\x0a' &&
    b[1] == b'\x06' &&
    b[2] == b'A' &&
    b[3] == b'0' &&
    b[4] == b'0' &&
    b[5] == b'0' &&
    b[6] == b'0' &&
    b[7] == b'0' {
    return "dan_any.adapter.iqiyi-pb"
  }
  // Check v3 bundle vs bili-pb vs danuni-v2-pb vs tencent-pb vs xigua-pb via wire scan
  let (tag0, p1) = @scan.pb_read_varint(b, 0, n)
  let f0 = (tag0 >> 3).to_int()
  let wt0 = (tag0 & 7UL).to_int()
  if wt0 == 2 && p1 < n {
    let (len0, p2) = @scan.pb_read_varint(b, p1, n)
    let e0 = p2 + len0.to_int()
    if len0 > 0UL && e0 <= n && e0 > p2 {
      if f0 == 9 {
        return "dan_any.adapter.bili-pb-command"
      }
      if f0 == 1 {
        // Inspect inner fields to distinguish bili-pb / tencent-pb / xigua-pb / danuni-v2-pb / danuni-v3-bundle
        let mut has_f1_str = false
        let mut has_f2_msg = false
        let mut has_f3_str = false
        let mut has_f7_str = false
        let mut has_f8_str = false
        let mut has_f8_var = false
        let mut j = p2
        while j < e0 {
          let (it, ip1) = @scan.pb_read_varint(b, j, e0)
          let inf = (it >> 3).to_int()
          let iwt = (it & 7UL).to_int()
          if inf == 1 && iwt == 2 {
            has_f1_str = true
          }
          if inf == 2 && iwt == 2 {
            has_f2_msg = true
          }
          if inf == 3 && iwt == 2 {
            has_f3_str = true
          }
          if inf == 7 && iwt == 2 {
            has_f7_str = true
          }
          if inf == 8 && iwt == 2 {
            has_f8_str = true
          }
          if inf == 8 && iwt == 0 {
            has_f8_var = true
          }
          j = @scan.pb_skip_field(b, iwt, ip1, e0)
        }
        if has_f1_str && has_f2_msg && !has_f7_str && !has_f8_str {
          return "dan_any.adapter.danuni-v3-bundle"
        }
        if has_f1_str && has_f8_str {
          return "dan_any.adapter.danuni-v2-pb"
        }
        if has_f3_str && has_f8_var {
          return "dan_any.adapter.tencent-pb"
        }
        if has_f3_str && !has_f7_str {
          return "dan_any.adapter.xigua-pb"
        }
        if has_f7_str {
          return "dan_any.adapter.bili-pb"
        }
      }
    }
  }
  // 6. Delimited text fallback (requires >= 60% valid timestamp lines)
  if looks_like_delimited(head) {
    return "dan_any.adapter.generic-delimited"
  }
  ""
}
