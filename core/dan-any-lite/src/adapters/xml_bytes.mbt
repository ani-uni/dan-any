// Single-pass zero-DOM XML scanners for all 3 XML adapters (bili-xml, iqiyi-xml, tucao-xml).
// Tolerates unescaped '<' inside text bodies by scanning directly to the closing tag.

///|
pub fn parse_bili_xml_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i + 5 < n {
    if b[i] == b'<' &&
      b[i + 1] == b'd' &&
      (
        b[i + 2] == b' ' ||
        b[i + 2] == b'\t' ||
        b[i + 2] == b'\n' ||
        b[i + 2] == b'\r'
      ) {
      let mut gt = i + 3
      while gt < n && b[gt] != b'>' {
        gt += 1
      }
      if gt >= n {
        break
      }
      let (ps, pe) = @scan.xml_find_attr(b, i + 2, gt, "p")
      let body_s = gt + 1
      let body_e = @scan.xml_find_tag_close(b, body_s, n, "d")
      if body_e < 0 {
        i = gt + 1
        continue
      }
      if ps >= 0 && pe > ps {
        let mut pos_ms = 0U
        let mut placement = @model.PLACEMENT_SCROLL_RTL
        let mut flags = 0U
        let mut font_size = @model.DEFAULT_FONT_SIZE
        let mut color_rgb = @model.COLOR_WHITE
        let mut send_time = 0L
        let mut author = ""
        let mut id = ""
        let mut idx = 0
        let mut fs = ps
        for k in ps..<=pe {
          if k == pe || b[k] == b',' {
            if idx == 0 {
              pos_ms = @model.parse_sec_bytes_to_ms(b, fs, k)
            } else if idx == 1 {
              let mode = @model.parse_i64_bytes(b, fs, k).to_int()
              placement = @model.bili_mode_to_lite_mode(mode)
              flags = @model.bili_native_flags(mode)
            } else if idx == 2 {
              let v = @model.parse_i64_bytes(b, fs, k).to_int()
              if v > 0 {
                font_size = v
              }
            } else if idx == 3 {
              color_rgb = @model.parse_i64_bytes(b, fs, k)
                .to_int()
                .reinterpret_as_uint() &
                0xFFFFFFU
            } else if idx == 4 {
              let v = @model.parse_i64_bytes(b, fs, k)
              if v > 0L {
                send_time = v
              }
            } else if idx == 6 {
              author = @model.decode_utf8_lossy(b, fs, k)
            } else if idx == 7 {
              let raw_id = @model.decode_utf8_lossy(b, fs, k)
              if raw_id.length() > 0 && raw_id != "0" {
                id = raw_id
              }
            }
            idx += 1
            fs = k + 1
          }
        }
        let text = @model.unescape_xml_bytes(b, body_s, body_e)
        out.push(
          @model.LiteRecord::new(
            id~,
            position_ms=pos_ms,
            placement~,
            color_rgb~,
            flags~,
            font_size~,
            send_time~,
            author~,
            text~,
          ),
        )
      }
      i = body_e + 4
    } else {
      i += 1
    }
  }
  out
}

///|
pub fn parse_iqiyi_xml_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i + 12 < n {
    if b[i] == b'<' &&
      b[i + 1] == b'b' &&
      b[i + 2] == b'u' &&
      b[i + 3] == b'l' &&
      b[i + 4] == b'l' &&
      b[i + 5] == b'e' &&
      b[i + 6] == b't' &&
      b[i + 7] == b'I' &&
      b[i + 8] == b'n' &&
      b[i + 9] == b'f' &&
      b[i + 10] == b'o' &&
      (b[i + 11] == b'>' || b[i + 11] == b' ') {
      let mut gt = i + 11
      while gt < n && b[gt] != b'>' {
        gt += 1
      }
      if gt >= n {
        break
      }
      let body_s = gt + 1
      let body_e = @scan.xml_find_tag_close(b, body_s, n, "bulletInfo")
      if body_e < 0 {
        break
      }
      let text = @scan.xml_child_text(b, body_s, body_e, "content")
      if text.length() > 0 {
        let id = @scan.xml_child_text(b, body_s, body_e, "contentId")
        let show_s = @scan.xml_child_text(b, body_s, body_e, "showTime")
        let pos_ms = @model.parse_sec_str_to_ms(show_s)
        let ct_s = @scan.xml_child_text(b, body_s, body_e, "contentType")
        let placement = iqiyi_content_type_to_mode(
          @model.parse_i64_str(ct_s).to_int(),
        )
        let col_s = @scan.xml_child_text(b, body_s, body_e, "color")
        let color_rgb = if col_s.length() > 0 {
          let h = @model.parse_hex_rgb_str(col_s)
          if h >= 0 {
            h.reinterpret_as_uint()
          } else {
            @model.COLOR_WHITE
          }
        } else {
          @model.COLOR_WHITE
        }
        let like_s = @scan.xml_child_text(b, body_s, body_e, "likeCount")
        let like_count = if like_s.length() > 0 {
          @model.parse_i64_str(like_s).to_int()
        } else {
          -1
        }
        // Derive send_time from 13-digit ms prefix of contentId (aligned with Full iqiyi-xml)
        let mut send_time = 0L
        let id_b = @utf8.encode(id)
        if id_b.length() >= 13 {
          let mut all_d = true
          for k in 0..<13 {
            if id_b[k] < b'0' || id_b[k] > b'9' {
              all_d = false
              break
            }
          }
          if all_d {
            let ms = @model.parse_i64_bytes(id_b, 0, 13)
            if ms > 0L {
              send_time = ms / 1000L
            }
          }
        }
        let author = @scan.xml_child_text(b, body_s, body_e, "uid")
        out.push(
          @model.LiteRecord::new(
            id~,
            position_ms=pos_ms,
            placement~,
            color_rgb~,
            like_count~,
            send_time~,
            author~,
            text~,
          ),
        )
      }
      i = body_e + 13
    } else {
      i += 1
    }
  }
  out
}

///|
pub fn parse_tucao_xml_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  let mut i = 0
  while i + 5 < n {
    if b[i] == b'<' &&
      b[i + 1] == b'd' &&
      (
        b[i + 2] == b' ' ||
        b[i + 2] == b'\t' ||
        b[i + 2] == b'\n' ||
        b[i + 2] == b'\r'
      ) {
      let mut gt = i + 3
      while gt < n && b[gt] != b'>' {
        gt += 1
      }
      if gt >= n {
        break
      }
      let (ps, pe) = @scan.xml_find_attr(b, i + 2, gt, "p")
      let body_s = gt + 1
      let body_e = @scan.xml_find_tag_close(b, body_s, n, "d")
      if body_e < 0 {
        i = gt + 1
        continue
      }
      if ps >= 0 && pe > ps {
        let mut pos_ms = 0U
        let mut placement = @model.PLACEMENT_SCROLL_RTL
        let mut font_size = @model.DEFAULT_FONT_SIZE
        let mut color_rgb = @model.COLOR_WHITE
        let mut send_time = 0L
        let mut idx = 0
        let mut fs = ps
        for k in ps..<=pe {
          if k == pe || b[k] == b',' {
            if idx == 0 {
              pos_ms = @model.parse_sec_bytes_to_ms(b, fs, k)
            } else if idx == 1 {
              let m = @model.parse_i64_bytes(b, fs, k).to_int()
              placement = match m {
                2 | 5 => @model.PLACEMENT_TOP
                3 | 4 => @model.PLACEMENT_BOTTOM
                6 => @model.PLACEMENT_SCROLL_LTR
                _ => @model.PLACEMENT_SCROLL_RTL
              }
            } else if idx == 2 {
              let v = @model.parse_i64_bytes(b, fs, k).to_int()
              if v > 0 {
                font_size = v
              }
            } else if idx == 3 {
              color_rgb = @model.parse_i64_bytes(b, fs, k)
                .to_int()
                .reinterpret_as_uint() &
                0xFFFFFFU
            } else if idx == 4 {
              let v = @model.parse_i64_bytes(b, fs, k)
              if v > 0L {
                send_time = v
              }
            }
            idx += 1
            fs = k + 1
          }
        }
        let text = @model.unescape_xml_bytes(b, body_s, body_e)
        out.push(
          @model.LiteRecord::new(
            position_ms=pos_ms,
            placement~,
            color_rgb~,
            font_size~,
            send_time~,
            text~,
          ),
        )
      }
      i = body_e + 4
    } else {
      i += 1
    }
  }
  out
}
