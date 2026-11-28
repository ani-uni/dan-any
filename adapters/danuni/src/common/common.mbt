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
/// v3 tags → v2 pool 数字 + attr 名数组（导出方向，映射规范 §3 反向）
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
    match parse_number(s.substring(end=s.length() - 1)) {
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
/// ISO8601 UTC 基本解析（YYYY-MM-DDTHH:MM:SS(.fff)?Z）；不支持时区偏移，失败返回 None
fn parse_iso_utc(s : String) -> @protobuf.Timestamp? {
  let len = s.length()
  if len < 20 || s.get_char(len - 1) != Some('Z') {
    return None
  }
  let num_at = fn(start : Int32, n : Int32) -> Int32? {
    let v = Ref(0)
    for i in 0..<n {
      match s.get_char(start + i) {
        Some(c) if c >= '0' && c <= '9' =>
          v.val = v.val * 10 + (c.to_int() - 48)
        _ => return None
      }
    }
    Some(v.val)
  }
  guard num_at(0, 4) is Some(year)
  guard s.get_char(4) == Some('-')
  guard num_at(5, 2) is Some(month)
  guard s.get_char(7) == Some('-')
  guard num_at(8, 2) is Some(day)
  guard s.get_char(10) == Some('T')
  guard num_at(11, 2) is Some(hour)
  guard s.get_char(13) == Some(':')
  guard num_at(14, 2) is Some(minute)
  guard s.get_char(16) == Some(':')
  guard num_at(17, 2) is Some(second)
  let mut frac_ms = 0
  if len > 20 && s.get_char(19) == Some('.') {
    let frac_digits = len - 21 // 排除末尾 Z
    guard frac_digits >= 1 && frac_digits <= 3
    guard num_at(20, frac_digits) is Some(frac)
    let mut f = frac
    for _ in frac_digits..<3 {
      f = f * 10
    }
    frac_ms = f
  } else if len != 20 {
    return None
  }
  let days_since_epoch = days_from_civil(year, month, day)
  let total_seconds = days_since_epoch * 86400 +
    hour * 3600 +
    minute * 60 +
    second
  Some({ seconds: total_seconds.to_int64(), nanos: frac_ms * 1000000, })
}

///|
/// 儒略日数算法（Howard Hinnant days_from_civil），返回 1970-01-01 起的天数
fn days_from_civil(y : Int32, m : Int32, d : Int32) -> Int32 {
  let y2 = if m <= 2 { y - 1 } else { y }
  let era = (if y2 >= 0 { y2 } else { y2 - 399 }) / 400
  let yoe = y2 - era * 400 // [0, 399]
  let mp = (m + 9) % 12 // [0, 11]
  let doy = (153 * mp + 2) / 5 + d - 1 // [0, 365]
  let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy // [0, 146096]
  era * 146097 + doe - 719468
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
/// UniID 字符串 "id@domain" 解析（v2 UniID.toString 格式）
pub fn parse_uni_id(s : String) -> (String, String)? {
  let parts = s.split("@").collect()
  match parts {
    [id, domain] => Some((id.to_string(), domain.to_string()))
    _ => None // 多个 @ 或无 @：非法
  }
}
