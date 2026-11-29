// 优酷弹幕 JSON 的三种 envelope 识别与条目提取。
//
// 官方有两条通道，响应形态三种：
// 1) MtopEnvelope：mtop 原始响应 {api,data:{result:"<JSON 字符串>"},ret,traceId,v}
//    —— 抓 mopen.youku.danmu.list 直接拿到的就是这种，data.result 是**字符串**
// 2) MtopInner：   上游已 JSON.parse 过的内层 {code:1,cost,data:{result:[...],count,scm}}
// 3) Cdn：         refreshAccessToken 的 listUrl 返回 {code:1,message,cost,data:{list:[...],...}}
//
// 三者 item 结构一致（字段去向见 sem.mbt 头注释），差别：
// CDN 的 item 无 createtime/ct/level/lid/ouid/status/type/uid2/ver，多 replies/showDigRank。
// 故 item 字段一律按可选处理，缺失不写扩展、不伪造。
//
// detect 强签名：目标数组首个对象同时含 `propertis` 与 `playat`。
// 该组合为优酷独有，已核对不与 mgtv(data.items)/tencent(barrage_list)/ddplay(comments)/
// baha(data.danmu)/dplayer(data 数组)/artplayer(裸数组) 冲突。

///|
/// 三种输入形态
#derive(Eq, Debug)
pub(all) enum YoukuEnvelope {
  /// mtop 原始响应：data.result 是 JSON 字符串
  MtopEnvelope(@jsonlib.Json)
  /// mtop 内层：data.result 是数组
  MtopInner(@jsonlib.Json)
  /// CDN 分片：data.list 是数组
  Cdn(@jsonlib.Json)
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
/// 判据：数组里首个对象元素含 `playat`，且含 `propertis` **或** `dan_any`。
///
/// - `propertis` + `playat` 是官方 item 的固有组合（官方每条都发 propertis）
/// - 允许 `dan_any` 替代 `propertis`：本适配器导出的条目在源侧本无 propertis 时
///   不合成该键（不伪造缺失字段），但会带 dan_any 载体；若只认 propertis，
///   适配器将无法识别自己的产物
/// - 扫描而非只看 arr[0]：官方数据里混入非对象元素（畸形/裁剪产物）不该让整份文件失去识别
fn is_youku_items(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        return o.contains("playat") && (o.contains("propertis") || o.contains("dan_any"))
      _ => continue
    }
  }
  false
}

///|
/// 从对象里取 `data` 子对象
fn data_of(root : @jsonlib.Json) -> Map[String, @jsonlib.Json]? {
  match root {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Object(d)) => Some(d)
        _ => None
      }
    _ => None
  }
}

///|
/// 解析 mtop 原始响应里 data.result 的字符串，判断内层是否优酷形态
fn mtop_inner_is_youku(raw : String) -> Bool {
  let parsed : Result[@jsonlib.Json, Error] = try {
    Ok(@jsonlib.parse(raw))
  } catch {
    _ => Err(Failure("inner json parse failed"))
  }
  match parsed {
    Ok(inner) =>
      match data_of(inner) {
        Some(d) =>
          match d.get("result") {
            Some(@jsonlib.Json::Array(arr)) => is_youku_items(arr)
            _ => false
          }
        None => false
      }
    Err(_) => false
  }
}

///|
/// 识别 envelope；非优酷形态 → None
pub fn detect_envelope(bytes : Bytes) -> YoukuEnvelope? {
  let root = match parse_json_opt(bytes) {
    Some(j) => j
    None => return None
  }
  let dmap = match data_of(root) {
    Some(d) => d
    None => return None
  }
  // 官方字段顺序：顶层 data.result 先于 data.list
  match dmap.get("result") {
    Some(@jsonlib.Json::String(raw)) =>
      if mtop_inner_is_youku(raw) {
        Some(YoukuEnvelope::MtopEnvelope(root))
      } else {
        None
      }
    Some(@jsonlib.Json::Array(arr)) =>
      if is_youku_items(arr) {
        Some(YoukuEnvelope::MtopInner(root))
      } else {
        None
      }
    _ =>
      match dmap.get("list") {
        Some(@jsonlib.Json::Array(arr)) =>
          if is_youku_items(arr) {
            Some(YoukuEnvelope::Cdn(root))
          } else {
            None
          }
        _ => None
      }
  }
}

///|
/// 取条目数组。MtopEnvelope 需要把 data.result 字符串二次解析。
pub fn items_of(env : YoukuEnvelope) -> Array[@jsonlib.Json]? {
  let root = match env {
    YoukuEnvelope::MtopEnvelope(r) => r
    YoukuEnvelope::MtopInner(r) => r
    YoukuEnvelope::Cdn(r) => r
  }
  let dmap = match data_of(root) {
    Some(d) => d
    None => return None
  }
  match env {
    YoukuEnvelope::MtopEnvelope(_) =>
      match dmap.get("result") {
        Some(@jsonlib.Json::String(raw)) => {
          let parsed : Result[@jsonlib.Json, Error] = try {
            Ok(@jsonlib.parse(raw))
          } catch {
            _ => Err(Failure("inner json parse failed"))
          }
          match parsed {
            Ok(inner) =>
              match data_of(inner) {
                Some(d) =>
                  match d.get("result") {
                    Some(@jsonlib.Json::Array(arr)) => Some(arr)
                    _ => None
                  }
                None => None
              }
            Err(_) => None
          }
        }
        _ => None
      }
    YoukuEnvelope::MtopInner(_) =>
      match dmap.get("result") {
        Some(@jsonlib.Json::Array(arr)) => Some(arr)
        _ => None
      }
    YoukuEnvelope::Cdn(_) =>
      match dmap.get("list") {
        Some(@jsonlib.Json::Array(arr)) => Some(arr)
        _ => None
      }
  }
}

///|
/// 取 envelope 的文档级元数据（分片/响应层的字段，不属于任何一条 item）。
/// 不能丢：这些是官方 envelope 的一等字段（code/cost/scm/extendData…），
/// 与 mgtv.doc / tencent.doc 同构处理。
pub fn doc_of(env : YoukuEnvelope) -> Map[String, @jsonlib.Json] {
  let out : Map[String, @jsonlib.Json] = Map::new()
  let root = match env {
    YoukuEnvelope::MtopEnvelope(r) => r
    YoukuEnvelope::MtopInner(r) => r
    YoukuEnvelope::Cdn(r) => r
  }
  // ---- 内层（mtop 原始响应的 data.result 解出来那一层）----
  let inner : @jsonlib.Json? = match env {
    YoukuEnvelope::MtopEnvelope(_) =>
      match data_of(root) {
        Some(d) =>
          match d.get("result") {
            Some(@jsonlib.Json::String(raw)) => {
              let parsed : Result[@jsonlib.Json, Error] = try {
                Ok(@jsonlib.parse(raw))
              } catch {
                _ => Err(Failure("inner json parse failed"))
              }
              match parsed {
                Ok(x) => Some(x)
                Err(_) => None
              }
            }
            _ => None
          }
        None => None
      }
    _ => Some(root)
  }
  match inner {
    Some(j) => {
      // 内层顶层标量：code / cost / message / success / msgCode / msgInfo / httpStatusCode
      match j {
        @jsonlib.Json::Object(m) =>
          for key in [
            "code",
            "cost",
            "message",
            "success",
            "msgCode",
            "msgInfo",
            "httpStatusCode",
          ] {
            match m.get(key) {
              Some(v) => out[key] = v
              None => ()
            }
          }
        _ => ()
      }
      // data 层：count / scm / extendData / interval / total
      match data_of(j) {
        Some(d) =>
          for key in ["count", "scm", "extendData", "interval", "total", "next"] {
            match d.get(key) {
              Some(v) => out[key] = v
              None => ()
            }
          }
        None => ()
      }
    }
    None => ()
  }
  // ---- 外层（三种 envelope 统一读顶层）----
  // MtopEnvelope：api / ret / traceId / v（外层）
  // MtopInner：与官方 mopen 内层同构，api 等键在顶层（若上游保留）
  // CDN：code / message / cost / extendData / success / msgCode / msgInfo / httpStatusCode
  // 全部在**顶层**（实测 samples/cdn-mat0.json 的 data 只有 list/count/scm）
  //
  // 统一读取范围是刻意的：导出产物是 mtop 内层，重导入后必须得到与首轮相同的
  // doc 键集，否则二次导出会多出 api/ret/traceId/v（幂等被破坏）。
  match root {
    @jsonlib.Json::Object(m) =>
      for key in [
        "api",
        "ret",
        "traceId",
        "v",
        "code",
        "message",
        "cost",
        "extendData",
        "success",
        "msgCode",
        "msgInfo",
        "httpStatusCode",
      ] {
        match m.get(key) {
          Some(v) => out[key] = v
          None => ()
        }
      }
    _ => ()
  }
  out
}
