// 爱壹帆 / 酷播弹幕 JSON 的两种 envelope 识别与条目提取。
//
// 官方有两条通道，响应形态两种，item 结构同构：
// 1) Web：GET {m10.*}/api/video/getBarrage?cinema=1&page=1&size=N&uniqueKey={lid}_{vid}
//         → {"ret":200,"data":{"code":0,"msg":null,"info":[{...}]},"msg":null}
//         条目数组在 data.info
// 2) App：GET api.tripdata.app/api/Video/GetBarrages?mediaKey=&videoId=&videoType=
//         → {"ret":200,"data":{"list":[{...}]},"msg":null}
//         条目数组在 data.list
//
// 两者字段差异（字段去向见 sem.mbt 头注释）：
// - Web 多：addTime / font / gid / lid / vid / cid / id / isDeleted / isOfficalUP /
//           processContext / reportCount
// - Web 的 second 是浮点（毫秒精度，实测 3 位小数），App 是整型（截断）
// 故 item 字段一律按可选处理：缺失不写扩展、不伪造。
//
// detect 强签名：目标数组里首个对象元素**同时**含 `guid` 与 `contxt`，
// 且 `second`、`position`、`uid` 都是数值。该五元组合为爱壹帆独有，
// 已核对不与以下冲突：
//   ddplay(comments: p/m) / baha(data.danmu) / mgtv(data.items) / tencent(barrage_list) /
//   youku(data.result|data.list + propertis/playat) / dplayer(data 数组) / artplayer(裸数组) /
//   danuni(v/danmakus) / animeko(danmakuList)

///|
/// 两种输入形态
#derive(Eq, Debug)
pub(all) enum AiyifanEnvelope {
  /// Web 通道：条目数组在 data.info
  Web(@jsonlib.Json)
  /// App 通道：条目数组在 data.list
  App(@jsonlib.Json)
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
/// 判据：对象是爱壹帆 item 形态 —— **只认 `guid` + `contxt` 这对平台独有字段名**。
///
/// `BarrageBean` 的字段名，两条通道 100% 命中；本仓库其余适配器全不冲突
/// （ddplay 用 `p`/`m`、baha/mgtv/tencent/dplayer/artplayer 用 `content`/`text`、
/// youku 用 `content`+`propertis`、danuni 用 `v`/`danmakus`）。
///
/// **刻意不把 `second`/`position`/`uid` 纳入签名**（2026-11-29 修正）：
/// ① `uid` 官方偶有 `null`（会员注销），一条畸形就让整份文件打不开；
/// ② 更关键的是**导出产物可能合理地不含 `second`/`position`** ——
///    跨格式记录（如 bili 高级弹幕）没有 `time`/`appearance`，transformer 按
///    "不伪造"原则不写这两个键；若把它们纳入签名，适配器将无法识别自己的产物。
///    缺失/非法字段由导入侧记 FieldLoss 处理，不影响识别。
fn is_aiyifan_item(o : Map[String, @jsonlib.Json]) -> Bool {
  o.contains("guid") && o.contains("contxt")
}

///|
/// 数组里是否存在爱壹帆 item（扫描而非只看 arr[0]：
/// 官方数据里混入非对象元素不该让整份文件失去识别）
fn has_aiyifan_item(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        if is_aiyifan_item(o) {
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
/// 识别 envelope；非爱壹帆形态 → None。
/// 顺序：根数组 → data.info（Web）→ data.list（App）。
fn detect_envelope_inner(root : @jsonlib.Json) -> AiyifanEnvelope? {
  match root {
    @jsonlib.Json::Array(arr) =>
      if has_aiyifan_item(arr) {
        Some(AiyifanEnvelope::Bare(root))
      } else {
        None
      }
    _ => {
      let dmap = match data_of(root) {
        Some(d) => d
        None => return None
      }
      match dmap.get("info") {
        Some(@jsonlib.Json::Array(arr)) =>
          if has_aiyifan_item(arr) {
            Some(AiyifanEnvelope::Web(root))
          } else {
            match dmap.get("list") {
              Some(@jsonlib.Json::Array(l)) =>
                if has_aiyifan_item(l) {
                  Some(AiyifanEnvelope::App(root))
                } else {
                  None
                }
              _ => None
            }
          }
        _ =>
          match dmap.get("list") {
            Some(@jsonlib.Json::Array(arr)) =>
              if has_aiyifan_item(arr) {
                Some(AiyifanEnvelope::App(root))
              } else {
                None
              }
            _ => None
          }
      }
    }
  }
}

///|
/// 识别 envelope（字节入口）
pub fn detect_envelope(bytes : Bytes) -> AiyifanEnvelope? {
  let root = match parse_json_opt(bytes) {
    Some(j) => j
    None => return None
  }
  detect_envelope_inner(root)
}

///|
/// 取条目数组
pub fn items_of(env : AiyifanEnvelope) -> Array[@jsonlib.Json]? {
  match env {
    AiyifanEnvelope::Bare(root) =>
      match root {
        @jsonlib.Json::Array(arr) => Some(arr)
        _ => None
      }
    AiyifanEnvelope::Web(root) | AiyifanEnvelope::App(root) => {
      let dmap = match data_of(root) {
        Some(d) => d
        None => return None
      }
      let key = match env {
        AiyifanEnvelope::Web(_) => "info"
        _ => "list"
      }
      match dmap.get(key) {
        Some(@jsonlib.Json::Array(arr)) => Some(arr)
        _ => None
      }
    }
  }
}

///|
/// 取 envelope 的文档级元数据（不属于任何一条 item，但不能丢）。
///
/// 顶层的 `ret`/`msg` 与 `data` 层的 `code`/`msg` 是**四个不同字段**（实测：
/// 签名失败时 ret=200、data.code=1、data.msg="用户签名错误"、顶层 msg=null），
/// 因此 data 层用 `data_code`/`data_msg` 前缀键存放，避免与顶层同名键互相覆盖。
/// 读取范围对两种 envelope **统一**，否则导出产物重导入后 doc 键集会变（幂等被破坏）。
pub fn doc_of(env : AiyifanEnvelope) -> Map[String, @jsonlib.Json] {
  let out : Map[String, @jsonlib.Json] = Map([])
  let root = match env {
    AiyifanEnvelope::Web(r) => Some(r)
    AiyifanEnvelope::App(r) => Some(r)
    AiyifanEnvelope::Bare(_) => None
  }
  match root {
    Some(@jsonlib.Json::Object(m)) => {
      for key in ["ret", "msg"] {
        match m.get(key) {
          Some(v) => out[key] = v
          None => ()
        }
      }
      match data_of_map(m) {
        Some(d) => {
          match d.get("code") {
            Some(v) => out["data_code"] = v
            None => ()
          }
          match d.get("msg") {
            Some(v) => out["data_msg"] = v
            None => ()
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
/// data 层 `code`（官方 0/1；缺失 → None）
pub fn envelope_code(env : AiyifanEnvelope) -> Int? {
  let doc = doc_of(env)
  match doc.get("data_code") {
    Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
    _ => None
  }
}
