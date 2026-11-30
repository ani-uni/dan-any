// 韩剧TV / 韩小圈弹幕 JSON 的 envelope 识别与条目提取。
//
// 官方只有**一条**明文通道（TV 加密通道不纳入，理由见 sem.mbt 头注释）：
//   GET https://hxqapi.hiyun.tv/api/danmu/playItem/list
//       ?pid={pid}&prevId={lastId}&fromAxis={ms}&toAxis={ms}&offset=0
//   Headers: Content-Type: application/json + 浏览器 UA（无需签名/身份）
//   → {"rescode":0,"ts":1795968039204,"lastId":459979106,"nextAxis":23380,
//      "more":1,"danmus":[...]}
//
// 三种输入形态（同构 item）：
// 1) 原始响应：条目数组在根级 `danmus`
// 2) 包了一层：`{data:{danmus:[...]}}`（TV 端解密后即这种形态；宿主也可能包一层）
// 3) 兜底：根级裸数组（供宿主裁剪后的条目数组）
//
// detect 强签名：目标数组里**首个**对象元素同时含 `did` + `con` + `t` + `tp` + `sc`。
// 这套五元组合为韩剧TV 独有，已核对不与以下冲突：
//   aiyifan(guid+contxt) / ddplay(p+m) / baha·mgtv·tencent·dplayer·artplayer(content|text) /
//   youku(content+propertis) / danuni(v|danmakus) / animeko(danmakuList)
//
// 刻意**不把 `ec`/`fs`/`lc`/`bc`/`qua` 纳入签名**：后三者是可选字段（实测 41%/75%/99% 缺失），
// 且导出产物对跨格式记录会合理地不写它们（不伪造原则）。

///|
/// 三种输入形态
#derive(Eq, Debug)
pub(all) enum HanjutvEnvelope {
  /// 原始响应：根级 danmus
  Raw(@jsonlib.Json)
  /// 包一层：data.danmus
  Wrapped(@jsonlib.Json)
  /// 兜底：根级裸数组
  Bare(@jsonlib.Json)
}

///|
/// 解析字节为 JSON（失败 → None，供 detect 使用）
fn parse_json_opt(bytes : Bytes) -> @jsonlib.Json? {
  let text : String = try {
    @utf8.decode(bytes.clamped_view())
  } catch {
    _ => return None
  }
  if text == "" {
    return None
  }
  let parsed : Result[@jsonlib.Json, Error] = try {
    Ok(@jsonlib.parse(text))
  } catch {
    _ => Err(Failure("json parse failed"))
  }
  match parsed {
    Ok(j) => Some(j)
    Err(_) => None
  }
}

///|
/// 判据：对象是韩剧TV item 形态 —— `did` + `con` + `t` + `tp` + `sc` 五键齐备。
///
/// `t` 是毫秒时间、`tp` 是位置类型、`sc` 是起始色，三者同时出现且键名为两字母短名的
/// 只有韩剧TV（bili 用 progress/mode/color 全名，ddplay 用 p/m）。
fn is_hanjutv_item(o : Map[String, @jsonlib.Json]) -> Bool {
  o.contains("did") &&
  o.contains("con") &&
  o.contains("t") &&
  o.contains("tp") &&
  o.contains("sc")
}

///|
/// 数组里是否存在韩剧TV item（扫描而非只看 arr[0]：混入非对象元素不该让整份文件失去识别）
fn has_hanjutv_item(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        if is_hanjutv_item(o) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
/// 从对象 Map 里取 `data` 子对象
fn data_of_map(m : Map[String, @jsonlib.Json]) -> Map[String, @jsonlib.Json]? {
  match m.get("data") {
    Some(@jsonlib.Json::Object(d)) => Some(d)
    _ => None
  }
}

///|
/// 识别 envelope；非韩剧TV 形态 → None。
/// 顺序：根数组 → 根级 danmus → data.danmus。
fn detect_envelope_inner(root : @jsonlib.Json) -> HanjutvEnvelope? {
  match root {
    @jsonlib.Json::Array(arr) =>
      if has_hanjutv_item(arr) {
        Some(HanjutvEnvelope::Bare(root))
      } else {
        None
      }
    @jsonlib.Json::Object(m) =>
      match m.get("danmus") {
        Some(@jsonlib.Json::Array(_)) => Some(HanjutvEnvelope::Raw(root))
        _ =>
          match data_of_map(m) {
            Some(d) =>
              match d.get("danmus") {
                Some(@jsonlib.Json::Array(_)) => Some(HanjutvEnvelope::Wrapped(root))
                _ => None
              }
            None => None
          }
      }
    _ => None
  }
}

///|
/// 识别 envelope（字节入口）
pub fn detect_envelope(bytes : Bytes) -> HanjutvEnvelope? {
  let root = match parse_json_opt(bytes) {
    Some(j) => j
    None => return None
  }
  detect_envelope_inner(root)
}

///|
/// 取条目数组
pub fn items_of(env : HanjutvEnvelope) -> Array[@jsonlib.Json]? {
  match env {
    HanjutvEnvelope::Bare(root) =>
      match root {
        @jsonlib.Json::Array(arr) => Some(arr)
        _ => None
      }
    HanjutvEnvelope::Raw(root) =>
      match root {
        @jsonlib.Json::Object(m) =>
          match m.get("danmus") {
            Some(@jsonlib.Json::Array(arr)) => Some(arr)
            _ => None
          }
        _ => None
      }
    HanjutvEnvelope::Wrapped(root) =>
      match root {
        @jsonlib.Json::Object(m) =>
          match data_of_map(m) {
            Some(d) =>
              match d.get("danmus") {
                Some(@jsonlib.Json::Array(arr)) => Some(arr)
                _ => None
              }
            None => None
          }
        _ => None
      }
  }
}

///|
/// 取 envelope 的文档级元数据（不属于任何一条 item，但不能丢）。
///
/// 顶层 `rescode`/`ts`/`lastId`/`nextAxis`/`more` 是翻页游标与服务端时间戳：
/// - `ts` 是**服务端响应时刻**（不是弹幕发送时间），不进 send_time
/// - `lastId`/`nextAxis`/`more` 是游标，重放时无用但必须保留以保 byte 级往返
/// Wrapped 形态的 data 层若有同名键，用 `data_` 前缀避免覆盖（与 aiyifan doc 同款教训）。
pub fn doc_of(env : HanjutvEnvelope) -> Map[String, @jsonlib.Json] {
  let out : Map[String, @jsonlib.Json] = Map([])
  let root = match env {
    HanjutvEnvelope::Raw(r) => Some(r)
    HanjutvEnvelope::Wrapped(r) => Some(r)
    HanjutvEnvelope::Bare(_) => None
  }
  match root {
    Some(@jsonlib.Json::Object(m)) => {
      for key in ["rescode", "ts", "lastId", "nextAxis", "more"] {
        match m.get(key) {
          Some(v) => out[key] = v
          None => ()
        }
      }
      match data_of_map(m) {
        Some(d) => {
          for key in ["rescode", "ts", "lastId", "nextAxis", "more"] {
            match d.get(key) {
              Some(v) => out["data_" + key] = v
              None => ()
            }
          }
        }
        None => ()
      }
    }
    _ => ()
  }
  out
}

///|
/// 顶层 `rescode`（官方 0；缺失 → None）
pub fn envelope_rescode(env : HanjutvEnvelope) -> Int? {
  let doc = doc_of(env)
  match doc.get("rescode") {
    Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
    _ => None
  }
}

///|
/// 顶层 `more`（1=还有下一页；缺失 → None）
pub fn envelope_has_more(env : HanjutvEnvelope) -> Bool {
  let doc = doc_of(env)
  match doc.get("more") {
    Some(@jsonlib.Json::Number(n, ..)) => n.to_int() == 1
    Some(@jsonlib.Json::True) => true
    _ => false
  }
}

///|
/// doc Map → 键值对数组（保证导出顺序稳定）
pub fn doc_to_pairs(doc : Map[String, @jsonlib.Json]) -> Array[(String, @jsonlib.Json)] {
  let out : Array[(String, @jsonlib.Json)] = []
  for key in ["rescode", "ts", "lastId", "nextAxis", "more"] {
    match doc.get(key) {
      Some(v) => out.push((key, v))
      None => ()
    }
  }
  for key in ["data_rescode", "data_ts", "data_lastId", "data_nextAxis", "data_more"] {
    match doc.get(key) {
      Some(v) => out.push((key, v))
      None => ()
    }
  }
  out
}
