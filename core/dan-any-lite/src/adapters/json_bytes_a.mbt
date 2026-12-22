// Zero-DOM UTF-8 JSON Lite parsers (Group A: 12 major streaming platforms).
// Platforms: tencent, youku, mgtv, ddplay, hanjutv, hongguo, migu, sohu, renren, leshi, maiduidui, aiyifan.

///|
pub fn parse_tencent_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.locate_array_path(b, ["barrage_list"])
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut grad_end_rgb = -1
    let mut like_count = -1
    let mut send_time = 0L
    let mut author = ""
    let mut uin = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 7 && @scan.key_eq(b, ks, ke, "content") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "id") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 11 && @scan.key_eq(b, ks, ke, "time_offset") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v >= 0L {
          pos_ms = v.to_int().reinterpret_as_uint()
        }
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "up_count") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        like_count = v.to_int()
        nx
      } else if klen == 11 && @scan.key_eq(b, ks, ke, "create_time") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v > 0L {
          send_time = v
        }
        nx
      } else if klen == 10 && @scan.key_eq(b, ks, ke, "track_type") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v == 1L {
          placement = @model.PLACEMENT_TOP
        }
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "vuid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if v.length() > 0 && v != "0" {
          author = v
        }
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "uin") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if v.length() > 0 && v != "0" {
          uin = v
        }
        nx
      } else if klen == 13 && @scan.key_eq(b, ks, ke, "content_style") {
        let (cs, nx) = @scan.read_json_str_or_num(b, vp, n)
        if cs.length() > 0 {
          let (c, ge) = parse_tencent_content_style(cs)
          color_rgb = c
          grad_end_rgb = ge
        }
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          grad_end_rgb~,
          like_count~,
          send_time~,
          author=if author.length() > 0 { author } else { uin },
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_youku_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  // Envelope 1: mtop { data: { result: "<JSON string>" } }
  let mut target = b
  let data_pos = @scan.find_obj_field(b, 0, n, "data")
  if data_pos >= 0 {
    let res_pos = @scan.find_obj_field(b, data_pos, n, "result")
    if res_pos >= 0 && res_pos < n && b[res_pos] == b'"' {
      let (inner_str, _) = @scan.read_json_str_or_num(b, res_pos, n)
      target = @utf8.encode(inner_str)
    }
  }
  let tn = target.length()
  let mut arr = @scan.locate_array_path(target, ["data", "result"])
  if arr < 0 {
    arr = @scan.locate_array_path(target, ["data", "list"])
  }
  if arr < 0 {
    arr = @scan.locate_array_path(target, ["result"])
  }
  if arr < 0 {
    return out
  }
  @scan.for_each_array_elem(target, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut like_count = -1
    let mut send_time = 0L
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(target, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 7 && @scan.key_eq(target, ks, ke, "content") {
        let (v, nx) = @scan.read_json_str_or_num(target, vp, tn)
        text = v
        nx
      } else if klen == 2 && @scan.key_eq(target, ks, ke, "id") {
        let (v, nx) = @scan.read_json_str_or_num(target, vp, tn)
        id = v
        nx
      } else if klen == 6 && @scan.key_eq(target, ks, ke, "playat") {
        let (v, nx) = @scan.read_json_i64(target, vp, tn)
        if v >= 0L {
          pos_ms = v.to_int().reinterpret_as_uint()
        }
        nx
      } else if klen == 3 && @scan.key_eq(target, ks, ke, "uid") {
        let (v, nx) = @scan.read_json_str_or_num(target, vp, tn)
        author = v
        nx
      } else if klen == 10 && @scan.key_eq(target, ks, ke, "createtime") {
        let (v, nx) = @scan.read_json_str_or_num(target, vp, tn)
        send_time = parse_beijing_datetime(v)
        nx
      } else if klen == 9 && @scan.key_eq(target, ks, ke, "propertis") {
        if vp < tn && target[vp] == b'"' {
          let (ps, nx) = @scan.read_json_str_or_num(target, vp, tn)
          let (pl, c) = parse_youku_propertis_str(ps)
          placement = pl
          color_rgb = c
          nx
        } else {
          let end_p = @scan.skip_json_val(target, vp, tn)
          let (pl, c) = parse_youku_propertis_str(
            @model.decode_utf8_lossy(target, vp, end_p),
          )
          placement = pl
          color_rgb = c
          end_p
        }
      } else if klen == 9 && @scan.key_eq(target, ks, ke, "extFields") {
        if vp < tn && target[vp] == b'"' {
          let (es, nx) = @scan.read_json_str_or_num(target, vp, tn)
          like_count = parse_youku_ext_fields_str(es)
          nx
        } else {
          let end_e = @scan.skip_json_val(target, vp, tn)
          like_count = parse_youku_ext_fields_str(
            @model.decode_utf8_lossy(target, vp, end_e),
          )
          end_e
        }
      } else {
        @scan.skip_json_val(target, vp, tn)
      }
    })
    if text.length() > 0 {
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
    next
  })
  out
}

///|
fn parse_mgtv_rgb_obj(b : Bytes, pos : Int32, n : Int32) -> Int32 {
  let mut r = -1
  let mut g = -1
  let mut bl = -1
  let _ = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
    if @scan.key_eq(b, ks, ke, "r") {
      let (v, nx) = @scan.read_json_i64(b, vp, n)
      r = v.to_int()
      nx
    } else if @scan.key_eq(b, ks, ke, "g") {
      let (v, nx) = @scan.read_json_i64(b, vp, n)
      g = v.to_int()
      nx
    } else if @scan.key_eq(b, ks, ke, "b") {
      let (v, nx) = @scan.read_json_i64(b, vp, n)
      bl = v.to_int()
      nx
    } else {
      @scan.skip_json_val(b, vp, n)
    }
  })
  if r >= 0 && g >= 0 && bl >= 0 && r <= 255 && g <= 255 && bl <= 255 {
    (r << 16) | (g << 8) | bl
  } else {
    -1
  }
}

///|
pub fn parse_mgtv_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.locate_array_path(b, ["data", "items"])
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut grad_end_rgb = -1
    let mut v2_up = -1
    let mut up_fb = -1
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 7 && @scan.key_eq(b, ks, ke, "content") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "ids") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "time") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v >= 0L {
          pos_ms = v.to_int().reinterpret_as_uint()
        }
        nx
      } else if klen == 11 && @scan.key_eq(b, ks, ke, "v2_position") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        placement = match v.to_int() {
          1 => @model.PLACEMENT_TOP
          2 => @model.PLACEMENT_BOTTOM
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "v2_color") {
        let mut left = -1
        let mut right = -1
        let nx = @scan.for_each_obj_field(b, vp, fn(ck_s, ck_e, cvp) {
          if @scan.key_eq(b, ck_s, ck_e, "color_left") {
            left = parse_mgtv_rgb_obj(b, cvp, n)
            @scan.skip_json_val(b, cvp, n)
          } else if @scan.key_eq(b, ck_s, ck_e, "color_right") {
            right = parse_mgtv_rgb_obj(b, cvp, n)
            @scan.skip_json_val(b, cvp, n)
          } else {
            @scan.skip_json_val(b, cvp, n)
          }
        })
        if left >= 0 {
          color_rgb = left.reinterpret_as_uint()
          if right >= 0 && right != left {
            grad_end_rgb = right
          }
        }
        nx
      } else if klen == 11 && @scan.key_eq(b, ks, ke, "v2_up_count") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        v2_up = v.to_int()
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "up") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        up_fb = v.to_int()
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "uid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if v != "0" {
          author = v
        }
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      let like_count = if v2_up >= 0 { v2_up } else { up_fb }
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          grad_end_rgb~,
          like_count~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_ddplay_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let arr = @scan.locate_array_path(b, ["comments"])
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut p_str = ""
    let mut text = ""
    let mut color_v2 = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 1 && @scan.key_eq(b, ks, ke, "m") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 1 && @scan.key_eq(b, ks, ke, "p") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        p_str = v
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "cid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "color_v2") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        color_v2 = v
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 && p_str.length() > 0 {
      let (pos_ms, placement, color_rgb, author) = parse_ddplay_p(p_str)
      let (_, grad_end_rgb) = parse_ddplay_color_v2(color_v2)
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          grad_end_rgb~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_hanjutv_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.locate_array_path(b, ["danmus"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, ["data", "danmus"])
  }
  if arr < 0 {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut sc = 0xFFFFFF
    let mut ec = -1
    let mut like_count = -1
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 3 && @scan.key_eq(b, ks, ke, "con") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "did") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 1 && @scan.key_eq(b, ks, ke, "t") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v >= 0L {
          pos_ms = v.to_int().reinterpret_as_uint()
        }
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "tp") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        placement = if v == 2L {
          @model.PLACEMENT_TOP
        } else {
          @model.PLACEMENT_SCROLL_RTL
        }
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "sc") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        sc = v.to_int() & 0xFFFFFF
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "ec") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        ec = v.to_int() & 0xFFFFFF
        nx
      } else if klen == 2 && @scan.key_eq(b, ks, ke, "lc") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        like_count = v.to_int()
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      let grad_end_rgb = if ec >= 0 && ec != sc { ec } else { -1 }
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb=sc.reinterpret_as_uint(),
          grad_end_rgb~,
          like_count~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_hongguo_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  // Web envelope: data.items[]
  let web_arr = @scan.locate_array_path(b, ["data", "items"])
  if web_arr >= 0 {
    @scan.for_each_array_elem(b, web_arr, fn(pos) {
      let mut id = ""
      let mut has_ms = false
      let mut pos_ms = 0U
      let mut like_count = -1
      let mut text = ""
      let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
        let klen = ke - ks
        if klen == 7 && @scan.key_eq(b, ks, ke, "content") {
          let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
          text = v
          nx
        } else if klen == 2 && @scan.key_eq(b, ks, ke, "id") {
          let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
          id = v
          nx
        } else if klen == 14 && @scan.key_eq(b, ks, ke, "offset_time_ms") {
          let (v, nx) = @scan.read_json_i64(b, vp, n)
          if v >= 0L {
            pos_ms = v.to_int().reinterpret_as_uint()
            has_ms = true
          }
          nx
        } else if klen == 11 && @scan.key_eq(b, ks, ke, "offset_time") {
          let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
          if !has_ms {
            pos_ms = v
          }
          nx
        } else if klen == 10 && @scan.key_eq(b, ks, ke, "digg_count") {
          let (v, nx) = @scan.read_json_i64(b, vp, n)
          like_count = v.to_int()
          nx
        } else if klen == 4 && @scan.key_eq(b, ks, ke, "stat") {
          @scan.for_each_obj_field(b, vp, fn(sks, ske, svp) {
            if @scan.key_eq(b, sks, ske, "digg_count") {
              let (v, nx) = @scan.read_json_i64(b, svp, n)
              like_count = v.to_int()
              nx
            } else {
              @scan.skip_json_val(b, svp, n)
            }
          })
        } else {
          @scan.skip_json_val(b, vp, n)
        }
      })
      if text.length() > 0 {
        out.push(
          @model.LiteRecord::new(id~, position_ms=pos_ms, like_count~, text~),
        )
      }
      next
    })
    return out
  }
  // App envelope: data.data_list[].comment
  let app_arr = @scan.locate_array_path(b, ["data", "data_list"])
  if app_arr < 0 {
    return out
  }
  @scan.for_each_array_elem(b, app_arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut like_count = -1
    let mut send_time = 0L
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      if @scan.key_eq(b, ks, ke, "comment") {
        @scan.for_each_obj_field(b, vp, fn(cks, cke, cvp) {
          if @scan.key_eq(b, cks, cke, "comment_id") {
            let (v, nx) = @scan.read_json_str_or_num(b, cvp, n)
            id = v
            nx
          } else if @scan.key_eq(b, cks, cke, "create_timestamp") {
            let (v, nx) = @scan.read_json_i64(b, cvp, n)
            if v > 0L {
              send_time = v
            }
            nx
          } else if @scan.key_eq(b, cks, cke, "common") {
            @scan.for_each_obj_field(b, cvp, fn(k2s, k2e, v2p) {
              if @scan.key_eq(b, k2s, k2e, "content") {
                if v2p < n && b[v2p] == b'{' {
                  @scan.for_each_obj_field(b, v2p, fn(k3s, k3e, v3p) {
                    if @scan.key_eq(b, k3s, k3e, "text") {
                      let (v, nx) = @scan.read_json_str_or_num(b, v3p, n)
                      text = v
                      nx
                    } else {
                      @scan.skip_json_val(b, v3p, n)
                    }
                  })
                } else {
                  let (v, nx) = @scan.read_json_str_or_num(b, v2p, n)
                  text = v
                  nx
                }
              } else if @scan.key_eq(b, k2s, k2e, "text") && text.length() == 0 {
                let (v, nx) = @scan.read_json_str_or_num(b, v2p, n)
                text = v
                nx
              } else {
                @scan.skip_json_val(b, v2p, n)
              }
            })
          } else if @scan.key_eq(b, cks, cke, "expand") {
            @scan.for_each_obj_field(b, cvp, fn(eks, eke, evp) {
              if @scan.key_eq(b, eks, eke, "offset_time") {
                let (v, nx) = @scan.read_json_i64(b, evp, n)
                if v >= 0L {
                  pos_ms = v.to_int().reinterpret_as_uint()
                }
                nx
              } else if @scan.key_eq(b, eks, eke, "danmaku_position_type") {
                let (v, nx) = @scan.read_json_i64(b, evp, n)
                placement = match v.to_int() {
                  1 => @model.PLACEMENT_BOTTOM
                  2 => @model.PLACEMENT_TOP
                  _ => @model.PLACEMENT_SCROLL_RTL
                }
                nx
              } else {
                @scan.skip_json_val(b, evp, n)
              }
            })
          } else if @scan.key_eq(b, cks, cke, "stat") {
            @scan.for_each_obj_field(b, cvp, fn(sks, ske, svp) {
              if @scan.key_eq(b, sks, ske, "digg_count") {
                let (v, nx) = @scan.read_json_i64(b, svp, n)
                like_count = v.to_int()
                nx
              } else {
                @scan.skip_json_val(b, svp, n)
              }
            })
          } else {
            @scan.skip_json_val(b, cvp, n)
          }
        })
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          like_count~,
          send_time~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_migu_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.locate_array_path(b, ["body", "result"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, ["result"])
  }
  if arr < 0 {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut textcolor = ""
    let mut color_list = ""
    let mut like_count = -1
    let mut send_time = 0L
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 3 && @scan.key_eq(b, ks, ke, "msg") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 7 &&
        @scan.key_eq(b, ks, ke, "content") &&
        text.length() == 0 {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 9 && @scan.key_eq(b, ks, ke, "commentId") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "playtime") {
        let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
        pos_ms = v
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "type") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        placement = match v {
          "4" => @model.PLACEMENT_BOTTOM
          "5" => @model.PLACEMENT_TOP
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        nx
      } else if klen == 9 && @scan.key_eq(b, ks, ke, "textcolor") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        textcolor = v
        nx
      } else if klen == 9 && @scan.key_eq(b, ks, ke, "colorList") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        color_list = v
        nx
      } else if klen == 11 && @scan.key_eq(b, ks, ke, "praiseCount") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        like_count = v.to_int()
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "tsl") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        send_time = if v > 100000000000L { v / 1000L } else { v }
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "uid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        author = v
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      let (cl0, cl1) = parse_migu_color_list(color_list)
      let color_rgb = if cl0 >= 0 {
        cl0.reinterpret_as_uint()
      } else if textcolor.length() > 0 {
        @model.parse_color_str(textcolor)
      } else {
        @model.COLOR_WHITE
      }
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          grad_end_rgb=cl1,
          like_count~,
          send_time~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_sohu_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  // Default color from info.dfopt.c or dfopt.c
  let mut default_color = @model.COLOR_WHITE
  let info_pos = @scan.find_obj_field(b, 0, n, "info")
  let root_pos = if info_pos >= 0 { info_pos } else { 0 }
  let dfopt_pos = @scan.find_obj_field(b, root_pos, n, "dfopt")
  if dfopt_pos >= 0 {
    let c_pos = @scan.find_obj_field(b, dfopt_pos, n, "c")
    if c_pos >= 0 {
      let (cs, _) = @scan.read_json_str_or_num(b, c_pos, n)
      if cs.length() > 0 {
        default_color = @model.parse_color_str(cs)
      }
    }
  }
  let mut arr = @scan.locate_array_path(b, ["info", "comments"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, ["comments"])
  }
  if arr < 0 {
    return out
  }
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut color_rgb = default_color
    let mut like_count = -1
    let mut send_time = 0L
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 1 && @scan.key_eq(b, ks, ke, "c") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 1 && @scan.key_eq(b, ks, ke, "i") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 1 && @scan.key_eq(b, ks, ke, "v") {
        let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
        pos_ms = v
        nx
      } else if klen == 1 && @scan.key_eq(b, ks, ke, "t") {
        if vp < n && b[vp] == b'{' {
          @scan.for_each_obj_field(b, vp, fn(tks, tke, tvp) {
            if @scan.key_eq(b, tks, tke, "c") {
              let (cs, nx) = @scan.read_json_str_or_num(b, tvp, n)
              if cs.length() > 0 {
                color_rgb = @model.parse_color_str(cs)
              }
              nx
            } else {
              @scan.skip_json_val(b, tvp, n)
            }
          })
        } else {
          @scan.skip_json_val(b, vp, n)
        }
      } else if klen == 6 && @scan.key_eq(b, ks, ke, "fcount") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        like_count = v.to_int()
        nx
      } else if klen == 7 && @scan.key_eq(b, ks, ke, "created") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v > 0L {
          send_time = v
        }
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "uid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        author = v
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          color_rgb~,
          like_count~,
          send_time~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_renren_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.locate_array_path(b, ["data", "danmuList"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut text = ""
    let mut p_str = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 1 && @scan.key_eq(b, ks, ke, "d") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 1 && @scan.key_eq(b, ks, ke, "p") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        p_str = v
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 && p_str.length() > 0 {
      let (pos_ms, color_rgb, send_time, author, id, like_count) = parse_renren_p(
        p_str,
      )
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          color_rgb~,
          like_count~,
          send_time~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
pub fn parse_leshi_json_bytes(raw : Bytes) -> Array[@model.LiteRecord] {
  let b = strip_jsonp_wrapper(raw)
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.locate_array_path(b, ["data", "list"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut font_size = @model.DEFAULT_FONT_SIZE
    let mut send_time = 0L
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 3 && @scan.key_eq(b, ks, ke, "txt") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "_id") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "start") {
        let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
        pos_ms = v
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "position") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        placement = match v.to_int() {
          1 => @model.PLACEMENT_TOP
          3 => @model.PLACEMENT_BOTTOM
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "color") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if v.length() > 0 {
          color_rgb = @model.parse_color_str(v)
        }
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "font") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        font_size = parse_leshi_font(v)
        nx
      } else if klen == 7 && @scan.key_eq(b, ks, ke, "addtime") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        if v > 0L {
          send_time = v
        }
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "uid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if is_nonzero_digits(v) {
          author = v
        }
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          font_size~,
          send_time~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}

///|
fn parse_maiduidui_item(
  b : Bytes,
  pos : Int32,
  n : Int32,
  bucket_ms : UInt32,
  out : Array[@model.LiteRecord],
) -> Int32 {
  let mut id = ""
  let mut pos_ms = bucket_ms
  let mut color0 = -1
  let mut color1 = -1
  let mut fallback_color = @model.COLOR_WHITE
  let mut fallback_opacity = -1
  let mut like_count = -1
  let mut author = ""
  let mut text = ""
  let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
    let klen = ke - ks
    if klen == 7 && @scan.key_eq(b, ks, ke, "content") {
      let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
      text = v
      nx
    } else if klen == 4 && @scan.key_eq(b, ks, ke, "uuid") {
      let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
      id = v
      nx
    } else if klen == 5 && @scan.key_eq(b, ks, ke, "times") {
      let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
      pos_ms = v
      nx
    } else if klen == 9 && @scan.key_eq(b, ks, ke, "colorList") {
      let i = @scan.skip_ws(b, vp, n)
      if i < n && b[i] == b'[' {
        @scan.for_each_array_elem(b, i + 1, fn(ep) {
          let (sv, nx) = @scan.read_json_str_or_num(b, ep, n)
          let h = @model.parse_hex_rgb_str(sv)
          if h >= 0 {
            if color0 < 0 {
              color0 = h
            } else if color1 < 0 {
              color1 = h
            }
          }
          nx
        })
      }
      @scan.skip_json_val(b, vp, n)
    } else if klen == 5 && @scan.key_eq(b, ks, ke, "color") {
      let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
      if v.length() > 0 {
        let (c, op) = parse_color_with_alpha_flex(v)
        fallback_color = c
        fallback_opacity = op
      }
      nx
    } else if klen == 7 && @scan.key_eq(b, ks, ke, "likeNum") {
      let (v, nx) = @scan.read_json_i64(b, vp, n)
      like_count = v.to_int()
      nx
    } else if klen == 10 && @scan.key_eq(b, ks, ke, "memberUuid") {
      let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
      author = v
      nx
    } else {
      @scan.skip_json_val(b, vp, n)
    }
  })
  if text.length() > 0 {
    let color_rgb = if color0 >= 0 {
      color0.reinterpret_as_uint()
    } else {
      fallback_color
    }
    let opacity = if color0 >= 0 { -1 } else { fallback_opacity }
    let grad_end_rgb = if color0 >= 0 && color1 >= 0 && color0 != color1 {
      color1
    } else {
      -1
    }
    out.push(
      @model.LiteRecord::new(
        id~,
        position_ms=pos_ms,
        color_rgb~,
        grad_end_rgb~,
        opacity~,
        like_count~,
        author~,
        text~,
      ),
    )
  }
  next
}

///|
pub fn parse_maiduidui_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let n = b.length()
  // Envelope 1: { data: [ { times, barrageList: [...] } ] }
  let data_arr = @scan.locate_array_path(b, ["data"])
  if data_arr >= 0 {
    @scan.for_each_array_elem(b, data_arr, fn(pos) {
      let mut bucket_ms = 0U
      let mut bl_pos = -1
      let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
        if @scan.key_eq(b, ks, ke, "times") {
          let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
          bucket_ms = v
          nx
        } else if @scan.key_eq(b, ks, ke, "barrageList") {
          bl_pos = @scan.skip_ws(b, vp, n)
          @scan.skip_json_val(b, vp, n)
        } else {
          @scan.skip_json_val(b, vp, n)
        }
      })
      if bl_pos >= 0 && bl_pos < n && b[bl_pos] == b'[' {
        @scan.for_each_array_elem(b, bl_pos + 1, fn(ep) {
          parse_maiduidui_item(b, ep, n, bucket_ms, out)
        })
      }
      next
    })
    return out
  }
  // Envelope 2: { barrageList: [...] } or bare array
  let mut arr = @scan.locate_array_path(b, ["barrageList"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, [])
  }
  if arr >= 0 {
    @scan.for_each_array_elem(b, arr, fn(ep) {
      parse_maiduidui_item(b, ep, n, 0U, out)
    })
  }
  out
}

///|
pub fn parse_aiyifan_json_bytes(b : Bytes) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  let mut arr = @scan.locate_array_path(b, ["data", "info"])
  if arr < 0 {
    arr = @scan.locate_array_path(b, ["data", "list"])
  }
  if arr < 0 {
    arr = @scan.locate_array_path(b, [])
  }
  if arr < 0 {
    return out
  }
  let n = b.length()
  @scan.for_each_array_elem(b, arr, fn(pos) {
    let mut id = ""
    let mut pos_ms = 0U
    let mut placement = @model.PLACEMENT_SCROLL_RTL
    let mut color_rgb = @model.COLOR_WHITE
    let mut opacity = -1
    let mut like_count = -1
    let mut author = ""
    let mut text = ""
    let next = @scan.for_each_obj_field(b, pos, fn(ks, ke, vp) {
      let klen = ke - ks
      if klen == 6 && @scan.key_eq(b, ks, ke, "contxt") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        text = v
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "guid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        id = v
        nx
      } else if klen == 6 && @scan.key_eq(b, ks, ke, "second") {
        let (v, nx) = @scan.read_json_sec_ms(b, vp, n)
        pos_ms = v
        nx
      } else if klen == 8 && @scan.key_eq(b, ks, ke, "position") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        placement = match v.to_int() {
          1 => @model.PLACEMENT_TOP
          2 => @model.PLACEMENT_BOTTOM
          _ => @model.PLACEMENT_SCROLL_RTL
        }
        nx
      } else if klen == 5 && @scan.key_eq(b, ks, ke, "color") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        let (c, op) = parse_hex_color_with_alpha(v)
        color_rgb = c
        opacity = op
        nx
      } else if klen == 4 && @scan.key_eq(b, ks, ke, "good") {
        let (v, nx) = @scan.read_json_i64(b, vp, n)
        like_count = v.to_int()
        nx
      } else if klen == 3 && @scan.key_eq(b, ks, ke, "uid") {
        let (v, nx) = @scan.read_json_str_or_num(b, vp, n)
        if v != "0" {
          author = v
        }
        nx
      } else {
        @scan.skip_json_val(b, vp, n)
      }
    })
    if text.length() > 0 {
      out.push(
        @model.LiteRecord::new(
          id~,
          position_ms=pos_ms,
          placement~,
          color_rgb~,
          opacity~,
          like_count~,
          author~,
          text~,
        ),
      )
    }
    next
  })
  out
}
