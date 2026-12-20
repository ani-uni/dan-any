// DanUni v2 语义映射辅助（映射规范：dan-any-v2-compat-mapping.md §1-§6）。
// v2 UniDMObj 字段语义来源：v2 仓库 src/core/dm.ts、src/adapters/danuni/json.ts、
// src/utils/migrations/v2/*、src/utils/modeExtCheck.ts、src/utils/transCtime.ts。

///|
/// v2 mode 数字（0=Normal,1=Bottom,2=Top,3=Reverse,4=Ext）→ v3 Placement
pub fn mode_to_placement(mode : Int32) -> @v3.Placement {
  match mode {
    0 => @v3.PLACEMENT_SCROLL_RTL // Normal
    1 => @v3.PLACEMENT_BOTTOM
    2 => @v3.PLACEMENT_TOP
    3 => @v3.PLACEMENT_SCROLL_LTR // Reverse
    _ => @v3.PLACEMENT_UNSPECIFIED
  } // Ext（4）：位置由 native 内容表达
}

///|
/// v3 placement → v2 mode 数字（导出方向）
pub fn placement_to_mode(p : @v3.Placement, content_is_native : Bool) -> Int32 {
  match p {
    @v3.PLACEMENT_SCROLL_RTL => 0 // Normal
    @v3.PLACEMENT_BOTTOM => 1
    @v3.PLACEMENT_TOP => 2
    @v3.PLACEMENT_SCROLL_LTR => 3 // Reverse
    @v3.PLACEMENT_UNSPECIFIED =>
      if content_is_native {
        4 // Ext
      } else {
        0
      }
    @v3.Placement::Unknown(_) => if content_is_native { 4 } else { 0 }
  }
}

///|
/// v2 pool 数字（0=Def,1=Sub,2=Adv,3=Ix）+ attr 名 → v3 tags（映射规范 §3）
pub fn tags_from_pool_attr(
  pool : Int32,
  attr : Array[String],
) -> Array[@v3.Tag] {
  let tags = []
  match pool {
    1 => tags.push(@v3.Tag::TAG_SUBTITLE)
    2 => tags.push(@v3.Tag::TAG_ADVANCED)
    3 => tags.push(@v3.Tag::TAG_INTERACTIVE)
    _ => () // Def：无 tag
  }
  for a in attr {
    match a {
      "Protect" => tags.push(@v3.Tag::TAG_PROTECTED)
      "FromLive" => tags.push(@v3.Tag::TAG_FROM_LIVE)
      // HighLike/Compatible/Reported/Unchecked/HasEvent/Hide：
      // HighLike→扩展载荷；Compatible→Fidelity；联邦四项→丢弃（映射规范 §3）
      _ => ()
    }
  }
  tags
}

///|
/// v3 tags → v2 pool 数字 + attr 名数组（导出方向，映射规范 §3 反向）。
/// 已降级的高级弹幕（TAG_DOWNGRADED）不再落高级池。
pub fn pool_attr_from_tags(
  tags : Array[@v3.Tag],
  semantic_lossy : Bool,
) -> (Int32, Array[String]) {
  let mut pool = 0
  for t in tags {
    match t {
      @v3.Tag::TAG_SUBTITLE => pool = 1
      @v3.Tag::TAG_ADVANCED => pool = 2
      @v3.Tag::TAG_INTERACTIVE => pool = 3
      _ => ()
    }
  }
  if tags.contains(@v3.Tag::TAG_DOWNGRADED) && pool == 2 {
    pool = 0
  }
  let attr = []
  for t in tags {
    match t {
      @v3.Tag::TAG_PROTECTED => attr.push("Protect")
      @v3.Tag::TAG_FROM_LIVE => attr.push("FromLive")
      _ => ()
    }
  }
  // v2 Compatible 语义 = 有语义损失（映射规范 D8）
  if semantic_lossy {
    attr.push("Compatible")
  }
  (pool, attr)
}

///|
/// v1 progress（浮点秒）→ v2 毫秒（截断，等价 v2 的 ~~(v1*1000)）
pub fn migrate_v1_progress(seconds : Double) -> Int32 {
  (seconds * 1000.0).to_int()
}

///|
/// 数字字符串 → Double（借助 JSON 数词语法：整数/浮点/指数/负数）
pub fn parse_number(s : String) -> Double? {
  let r : Result[Double?, Error] = Ok(
    match @json.parse(s) {
      @json.Json::Number(n, ..) => Some(n)
      _ => None
    },
  ) catch {
    _ => Ok(None)
  }
  match r {
    Ok(v) => v
    Err(_) => None
  }
}

///| v2 ctime 启发式（transCtime.ts 等价）：数字 < 100000000 视为秒，否则毫秒；

///|
/// 字符串 "123n" 为 bigint 字面量；ISO8601 UTC 基本解析；其余返回 None（调用方记报告）。
pub fn parse_ctime(jv : @json.Json) -> @protobuf.Timestamp? {
  match jv {
    @json.Json::Number(n, ..) => ts_from_number(n)
    @json.Json::String(s) => ts_from_string(s)
    _ => None
  }
}

///|
pub fn ts_from_number(n : Double) -> @protobuf.Timestamp? {
  // 与 v2 isMsTs 一致：< 1e8 视为秒
  let ms = if n < 100000000.0 { n * 1000.0 } else { n }
  Some(number_ms_to_ts(ms))
}

///|
pub fn ts_from_string(s : String) -> @protobuf.Timestamp? {
  // "123n" bigint 字面量
  if s.length() > 1 && s.get_char(s.length() - 1) == Some('n') {
    match parse_number(s[:s.length() - 1].to_owned()) {
      Some(n) => return ts_from_number(n)
      None => return None
    }
  }
  // 纯数字字符串
  match parse_number(s) {
    Some(n) => return ts_from_number(n)
    None => ()
  }
  // ISO8601 UTC 基本解析："YYYY-MM-DDTHH:MM:SS(.fff)?Z"
  parse_iso_utc(s)
}

///|
/// ISO8601 UTC 解析（"YYYY-MM-DDTHH:MM:SS(.fff)?Z"）→ Timestamp。
/// 用 moonbitlang/x/time 的日历实现，不再手写 Hinnant 历法换算。
/// 手写版只接受 UTC 的 `Z` 结尾；x/time 的 PlainDateTime 同样不支持时区偏移，语义一致。
fn parse_iso_utc(s : String) -> @protobuf.Timestamp? {
  let len = s.length()
  // 手写版的形态约束：至少 20 字符且以 Z 结尾（x/time 也要求 ISO，但这里保留
  // 与 v2 一致的前置判断，避免把 "2026-10-24T19:23:01+08:00" 之类当本地时间解析）
  if len < 20 || s.get_char(len - 1) != Some('Z') {
    return None
  }
  let body = s[:len - 1].to_owned()
  let parsed : Result[@time.PlainDateTime, Error] = try {
    Ok(@string.FromStr::from_str(body))
  } catch {
    _ => return None
  }
  match parsed {
    Ok(pd) => {
      let zoned : Result[@time.ZonedDateTime, Error] = try {
        Ok(@time.ZonedDateTime::from_plain(pd, zone=@time.utc_zone))
      } catch {
        _ => return None
      }
      match zoned {
        Ok(z) =>
          Some({
            seconds: z.to_unix_second(),
            nanos: z.nanosecond(),
          })
        Err(_) => None
      }
    }
    Err(_) => None
  }
}

///|
/// 毫秒数 → Timestamp
fn number_ms_to_ts(ms : Double) -> @protobuf.Timestamp {
  let total_ms = ms.to_int64()
  { seconds: total_ms / 1000, nanos: (total_ms % 1000 * 1000000).to_int(), }
}

///| modeExtCheck（v2 等价）：mode≠Ext 但 extra 携带高级弹幕数据 → 应强制 Ext。

///|
/// 返回 true 表示需要强制改写（调用方执行并记录到报告）。
pub fn mode_ext_check(mode : Int32, extra_json : @json.Json?) -> Bool {
  if mode == 4 {
    return false
  }
  match extra_json {
    Some(e) => has_advanced_extra(e)
    None => false
  }
}

///|
/// extra 对象是否携带高级弹幕数据（artplayer 任意对象 / bili.adv|bas|code|command）
pub fn has_advanced_extra(e : @json.Json) -> Bool {
  match e {
    @json.Json::Object(map) => {
      match map.get("artplayer") {
        Some(_) => return true
        None => ()
      }
      match map.get("bili") {
        Some(@json.Json::Object(bili)) =>
          return ["adv", "bas", "code", "command"]
            .iter()
            .any(k => bili.contains(k))
        _ => false
      }
    }
    _ => false
  }
}

///|
/// 剥离 extra 对象中的高级弹幕键（artplayer 与 bili.adv|bas|code|command），
/// 供 TAG_DOWNGRADED 记录导出时防止重导入被 mode_ext_check 改回 mode 4。
pub fn strip_advanced_extra(e : @json.Json) -> @json.Json? {
  match e {
    @json.Json::Object(map) => {
      let out : Map[String, @json.Json] = Map([])
      for k, v in map {
        if k == "artplayer" {
          continue
        }
        if k == "bili" {
          match v {
            @json.Json::Object(bili) => {
              let clean_bili : Map[String, @json.Json] = Map([])
              for bk, bv in bili {
                if bk == "adv" || bk == "bas" || bk == "code" || bk == "command" {
                  continue
                }
                clean_bili[bk] = bv
              }
              if clean_bili.length() > 0 {
                out[k] = @json.Json::object(clean_bili)
              }
            }
            _ => out[k] = v
          }
        } else {
          out[k] = v
        }
      }
      if out.length() > 0 { Some(@json.Json::object(out)) } else { None }
    }
    _ => Some(e)
  }
}

///|
/// UniID 字符串 "id@domain" 解析（v2 UniID.toString 格式）
pub fn parse_uni_id(s : String) -> (String, String)? {
  let parts = s.split("@").collect()
  match parts {
    [id, domain] => Some((id.to_owned(), domain.to_owned()))
    _ => None // 多个 @ 或无 @：非法
  }
}
