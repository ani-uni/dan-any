// 韩剧TV item → 扩展载荷划分。
//
// 关键设计（教训来自 youku/tencent/mgtv/aiyifan 会话）：
// raw 兜底必须按**各专用载荷实际写出的键集**动态判定，不能按字段名静态跳过。
// 否则"存在但形态不符"的值（如 `sc: "abc"`、`t: null`、`tp: 2.5`）
// 既不入专用载荷也不入 raw，永久丢失。

///|
fn hanjutv_ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform: @sem.HANJUTV_PLATFORM, payload_type, version: 1U, data: @utf8.encode(data) }
}

///|
fn obj_of(pairs : Array[(String, @jsonlib.Json)]) -> @jsonlib.Json {
  @json_ext.jobj(pairs)
}

///|
fn contains_key(pairs : Array[(String, @jsonlib.Json)], key : String) -> Bool {
  for p in pairs {
    if p.0 == key {
      return true
    }
  }
  false
}

///|
/// 把键值追加到指定载荷（同键只保留首次）
fn push_to(
  by_type : Map[String, Array[(String, @jsonlib.Json)]],
  payload_type : String,
  key : String,
  v : @jsonlib.Json,
) -> Unit {
  let cur = match by_type.get(payload_type) {
    Some(a) => a
    None => []
  }
  if !contains_key(cur, key) {
    cur.push((key, v))
  }
  by_type[payload_type] = cur
}

///|
/// 顶层键 → 专用载荷归属。返回空串表示"已单独建模"。
///
/// 已单独建模：`con`（→ content.text）、`did`（→ source_danmaku + record id）、
///             `t`（→ time）、`tp`（→ placement）、`sc`（→ font.color_argb）、
///             `dan_any`（→ 反向载体）
/// 形态判定的：`sc`/`ec`/`t`/`tp`/`lc`/`fs`/`qua` 是否被标准语义消费由
///             build_extensions 里的形态判断决定（与 aiyifan second/position 同款教训）
fn top_payload_of(key : String) -> String {
  match key {
    // 完全由标准语义 / 载体消费，不进扩展
    "con" | "did" | "dan_any" => ""
    // t / tp / sc 按**形态**分流（见 build_extensions）：
    // 合法值进专用载荷，非法值必须回 raw，否则既不在扩展也不在标准语义里 —— 静默丢失。
    "t" | "tp" | "sc" => ""
    // 结束色：sc≠ec 时是渐变（标准侧只有 color_argb 一个位），必须保留
    "ec" => @sem.HANJUTV_EXT_STYLE
    // 字号档位（恒 5，非像素）
    "fs" => @sem.HANJUTV_EXT_STYLE
    // 计数字段：lc 按形态分流（见 build_extensions）；bc/qua 静态进 signals
    "lc" => ""
    "bc" | "qua" => @sem.HANJUTV_EXT_SIGNALS
    _ => @sem.HANJUTV_EXT_RAW
  }
}

///|
/// 把 item 的全部键分流进专用载荷 + raw 兜底。
///
/// 规则：
/// - `con`/`did`/`dan_any` 完全由标准语义/载体消费，不进扩展
/// - `sc`：合法 RGB → 进 style 作原值**且**从 raw 摘掉；非法 → 留 raw
/// - `t`：合法毫秒 → 从 raw 摘掉；非法 → 留 raw
/// - `tp`：实测值 1/2 → 进 origin_mode **且**从 raw 摘掉；其它 → 留 raw
/// - `lc`：合法计数 → signals（**不发 WeightSignal**，对齐 bili like_count）；非法 → raw
/// - 其余键按 top_payload_of 静态归属
fn build_extensions(
  map : Map[String, @jsonlib.Json],
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let by_type : Map[String, Array[(String, @jsonlib.Json)]] = Map::new()
  // ---- 顶层键静态分流 ----
  for key in map.keys() {
    let target = top_payload_of(key)
    if target == "" {
      continue
    }
    match map.get(key) {
      Some(v) => push_to(by_type, target, key, v)
      None => ()
    }
  }
  // ---- t：原值一律保留（导出靠原值保证整数形态与字节级往返）----
  // 合法值已被 time.position_ms 消费，但标准侧只有 uint32，拿不回原始 JSON 数字形态。
  match map.get("t") {
    Some(v) => push_to(by_type, @sem.HANJUTV_EXT_RAW, "t", v)
    None => ()
  }
  // ---- tp：实测值 1/2 → origin_mode（导出优先取原值）；其余 → raw ----
  match map.get("tp") {
    Some(v) =>
      match v {
        @jsonlib.Json::Number(n, ..) =>
          if @sem.is_observed_tp(n.to_int()) {
            push_to(by_type, @sem.HANJUTV_EXT_ORIGIN_MODE, "tp", v)
          } else {
            push_to(by_type, @sem.HANJUTV_EXT_RAW, "tp", v)
          }
        _ => push_to(by_type, @sem.HANJUTV_EXT_RAW, "tp", v)
      }
    None => ()
  }
  // ---- sc：合法 24 位 RGB → style（原值保真，标准侧 color_argb 带 alpha 反推不出原始写法）；非法 → raw ----
  match map.get("sc") {
    Some(v) =>
      match v {
        @jsonlib.Json::Number(n, ..) =>
          if @sem.is_valid_rgb(n.to_int64()) {
            push_to(by_type, @sem.HANJUTV_EXT_STYLE, "sc", v)
          } else {
            push_to(by_type, @sem.HANJUTV_EXT_RAW, "sc", v)
          }
        _ => push_to(by_type, @sem.HANJUTV_EXT_RAW, "sc", v)
      }
    None => ()
  }
  // ---- lc：合法计数 → signals；非法形态/越界 → raw（两者互斥，不能同时在两处）----
  // 早期版本先把 lc 归入 signals 又把非法值补进 raw，导致畸形 lc 同时出现在两个载荷里，
  // 违反"各专用载荷键集互斥"。
  match map.get("lc") {
    Some(v) =>
      match v {
        @jsonlib.Json::Number(n, ..) =>
          if @sem.is_valid_counter(n.to_int64()) {
            push_to(by_type, @sem.HANJUTV_EXT_SIGNALS, "lc", v)
          } else {
            push_to(by_type, @sem.HANJUTV_EXT_RAW, "lc", v)
          }
        _ => push_to(by_type, @sem.HANJUTV_EXT_RAW, "lc", v)
      }
    None => ()
  }
  // ---- 产出（空载荷不写；固定顺序保证两次导出字节一致）----
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  for pt in [
    @sem.HANJUTV_EXT_RAW,
    @sem.HANJUTV_EXT_SIGNALS,
    @sem.HANJUTV_EXT_STYLE,
    @sem.HANJUTV_EXT_ORIGIN_MODE,
  ] {
    match by_type.get(pt) {
      Some(pairs) =>
        if pairs.length() > 0 {
          out.push(hanjutv_ext(pt, obj_of(pairs).stringify()))
        }
      None => ()
    }
  }
  out
}

///|
/// 取某专用载荷的键值对（导出用）。
///
/// **顺序必须确定**：Map 的键迭代序依赖内部哈希实现，同一进程内稳定但跨进程/跨目标
/// 不保证 —— 而导出要求的幂等是"任意两次导出字节相同"。故按**已知键序**排序，
/// 未知键追加在末尾并按字典序排，保证任何输入下顺序都可复现。
fn payload_of(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
) -> Array[(String, @jsonlib.Json)] {
  for e in exts {
    if e.payload_type == payload_type {
      let text = try {
        @utf8.decode(e.data)
      } catch {
        _ => ""
      }
      let parsed : Result[@jsonlib.Json, Error] = try {
        Ok(@jsonlib.parse(text))
      } catch {
        _ => Err(Failure("bad payload"))
      }
      match parsed {
        Ok(@jsonlib.Json::Object(m)) => {
          let out : Array[(String, @jsonlib.Json)] = []
          let known = [
            "did", "t", "con", "fs", "sc", "ec", "tp", "lc", "bc", "qua",
          ]
          for k in known {
            match m.get(k) {
              Some(v) => out.push((k, v))
              None => ()
            }
          }
          // 未知键（平台未来新增字段）：按字典序追加，保证顺序可复现
          let rest : Array[String] = []
          for k in m.keys() {
            let mut is_known = false
            for kk in known {
              if kk == k {
                is_known = true
              }
            }
            if !is_known {
              rest.push(k)
            }
          }
          rest.sort()
          for k in rest {
            match m.get(k) {
              Some(v) => out.push((k, v))
              None => ()
            }
          }
          return out
        }
        _ => return []
      }
    }
  }
  []
}

///|
/// 在所有载荷里找某键（raw / signals / style / origin_mode 顺序）
fn find_in_payloads(
  exts : Array[@v3.ExtensionPayload],
  key : String,
) -> @jsonlib.Json? {
  for pt in [
    @sem.HANJUTV_EXT_RAW,
    @sem.HANJUTV_EXT_SIGNALS,
    @sem.HANJUTV_EXT_STYLE,
    @sem.HANJUTV_EXT_ORIGIN_MODE,
  ] {
    for p in payload_of(exts, pt) {
      if p.0 == key {
        return Some(p.1)
      }
    }
  }
  None
}
