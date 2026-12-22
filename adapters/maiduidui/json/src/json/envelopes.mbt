// 埋堆堆（maiduidui）弹幕 JSON 的 envelope 识别与条目提取。
//
// 官方唯一载体（明文 JSON，需 App 签名但**无需登录/身份**）：
//   POST https://mob.mddcloud.com.cn/api/barrage/vodBarrage396.action
//   → {"msgType":0,"msg":"操作成功","data":[{"times":N,"barrageList":[...]}, ...]}
//
// `data` 是**桶数组**：每个元素 {times, barrageList}，times 是秒级桶号。
// 一次请求返回 60 个桶，窗口 = [请求 times − 4, 请求 times + 55]，
// 故按 60 秒步进会重复 4 个桶 → 导入侧按 uuid 去重（见 adapter.mbt）。
//
// 三种输入形态（同构 item）：
// 1) 原始响应：条目在 `data[].barrageList[]`
// 2) 包一层：`{data:{...}}` 之外的宿主包装——本适配器不猜，按"含 barrageList 键"识别
// 3) 兜底：根级裸数组（条目数组，供宿主摊平后传入）
//
// detect 强签名：目标数组里**首个**对象元素同时含
// `uuid` + `content` + `times` + `colorList` + `barrageUuid`。
// 这套五元组合为埋堆堆独有（其它平台的 times 都不是秒级桶号，且没有 colorList
// 这种"配色方案数组"）。已核对不与以下冲突：
//   hanjutv(did+con+t+tp+sc) / aiyifan(guid+contxt) / ddplay(p+m) /
//   baha·mgtv·tencent·dplayer·artplayer(content|text) / youku(content+propertis) /
//   danuni(v|danmakus) / animeko(danmakuList)
//
// 刻意**不把 `color`/`isBarrageEmoji`/`emojiUuidList`/`likeNum`/`unLikeNum`/`role*`
// 纳入签名**：`color` 是官方弃用冗余字段、`emojiUuidList` 只在 9.8% 出现、
// `role*` 本剧恒空，且导出产物对跨格式记录会合理地不写它们（不伪造原则）。

///|
/// 三种输入形态
#derive(Eq, Debug)
pub(all) enum MaiduiduiEnvelope {
  /// 原始响应：根级 data[].barrageList
  Raw(@jsonlib.Json)
  /// 包一层：根级 barrageList
  Wrapped(@jsonlib.Json)
  /// 兜底：根级裸数组（已摊平的条目）
  Bare(@jsonlib.Json)
}

///|
/// 解析字节为 JSON（失败 → None，供 detect 使用）
///|
/// 判据：对象是埋堆堆 item 形态 —— `uuid` + `content` + `times` + `colorList`
/// + `barrageUuid` 五键齐备。
fn is_maiduidui_item(o : Map[String, @jsonlib.Json]) -> Bool {
  o.contains("uuid") &&
  o.contains("content") &&
  o.contains("times") &&
  o.contains("colorList") &&
  o.contains("barrageUuid")
}

///|
/// 数组里是否存在埋堆堆 item（扫描而非只看 arr[0]：混入非对象元素不该让整份文件失去识别）
fn has_maiduidui_item(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        if is_maiduidui_item(o) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
/// 桶数组是否像官方 `data`（每个元素含 barrageList 键）
fn looks_like_bucket_array(arr : Array[@jsonlib.Json]) -> Bool {
  if arr.length() == 0 {
    return false
  }
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        if o.contains("barrageList") {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
/// 识别 envelope；非埋堆堆形态 → None。
///
/// 顺序：根数组（先看裸条目、再看桶数组）→ 根级 barrageList → data 数组。
fn detect_envelope_inner(root : @jsonlib.Json) -> MaiduiduiEnvelope? {
  match root {
    @jsonlib.Json::Array(arr) =>
      if has_maiduidui_item(arr) {
        Some(MaiduiduiEnvelope::Bare(root))
      } else if looks_like_bucket_array(arr) {
        // 宿主可能只截取了 data 部分传入
        Some(MaiduiduiEnvelope::Raw(root))
      } else {
        None
      }
    @jsonlib.Json::Object(m) =>
      match m.get("barrageList") {
        Some(@jsonlib.Json::Array(_)) => Some(MaiduiduiEnvelope::Wrapped(root))
        _ =>
          match m.get("data") {
            // `data` 必须是**桶数组**（元素含 barrageList）才认。
            // 只判断"是数组"会把 dplayer 的 {code,data:[...]} 误判成埋堆堆。
            //
            // 空数组特例：该集无弹幕时官方就返回 {"msgType":0,"msg":"操作成功","data":[]}。
            // 此时靠根级 `msgType` + `msg` 这对官方独有键确认（dplayer 用 `code`，
            // danuni 用 `v`，animeko 用 `danmakuList`）。
            Some(@jsonlib.Json::Array(a)) =>
              if looks_like_bucket_array(a) {
                Some(MaiduiduiEnvelope::Raw(root))
              } else if a.length() == 0 && m.contains("msgType") && m.contains("msg") {
                Some(MaiduiduiEnvelope::Raw(root))
              } else {
                None
              }
            _ => None
          }
      }
    _ => None
  }
}

///|
/// 对外识别入口
pub fn detect_envelope(bytes : Bytes) -> MaiduiduiEnvelope? {
  match @jsonutil.parse_json_opt(bytes) {
    Some(j) => detect_envelope_inner(j)
    None => None
  }
}

///|
/// 裸数组里是否存在核心字段齐备的 item（显式 import 用；允许缺 colorList）
fn has_maiduidui_item_relaxed(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        if o.contains("content") &&
          o.contains("times") &&
          (o.contains("uuid") || o.contains("colorList") || o.contains("color") || o.contains("barrageUuid")) {
          return true
        }
      _ => ()
    }
  }
  false
}

///|
/// 显式 import 入口：接受核心字段齐备的裸数组（colorList 缺失时由 color 兜底）
pub fn detect_import_envelope(bytes : Bytes) -> MaiduiduiEnvelope? {
  match detect_envelope(bytes) {
    Some(e) => Some(e)
    None =>
      match @jsonutil.parse_json_opt(bytes) {
        Some(j) =>
          match j {
            @jsonlib.Json::Array(arr) =>
              if arr.length() > 0 && has_maiduidui_item_relaxed(arr) {
                Some(MaiduiduiEnvelope::Bare(j))
              } else {
                None
              }
            _ => None
          }
        None => None
      }
  }
}

///|
/// 从对象 Map 里取 `data` 子数组
fn data_array_of(m : Map[String, @jsonlib.Json]) -> Array[@jsonlib.Json]? {
  match m.get("data") {
    Some(@jsonlib.Json::Array(a)) => Some(a)
    _ => None
  }
}

///|
/// 摊平为条目数组。
///
/// - `Raw`：遍历桶数组，把每个桶的 `barrageList` 拼接
/// - `Wrapped`：根级 barrageList
/// - `Bare`：直接就是条目数组
pub fn items_of(env : MaiduiduiEnvelope) -> Array[@jsonlib.Json]? {
  match env {
    MaiduiduiEnvelope::Bare(j) =>
      match j {
        @jsonlib.Json::Array(a) => Some(a)
        _ => None
      }
    MaiduiduiEnvelope::Wrapped(j) =>
      match j {
        @jsonlib.Json::Object(m) =>
          match m.get("barrageList") {
            Some(@jsonlib.Json::Array(a)) => Some(a)
            _ => None
          }
        _ => None
      }
    MaiduiduiEnvelope::Raw(j) => {
      let buckets = match j {
        @jsonlib.Json::Array(a) => a
        @jsonlib.Json::Object(m) =>
          match data_array_of(m) {
            Some(a) => a
            None => return None
          }
        _ => return None
      }
      let out : Array[@jsonlib.Json] = []
      for b in buckets {
        match b {
          @jsonlib.Json::Object(bm) =>
            match bm.get("barrageList") {
              Some(@jsonlib.Json::Array(list)) => {
                for it in list {
                  out.push(it)
                }
              }
              _ => ()
            }
          _ => ()
        }
      }
      Some(out)
    }
  }
}

///|
/// 桶级元数据（供扩展保留：本适配器不建模桶结构，但桶号是官方分片游标）
pub fn buckets_of(env : MaiduiduiEnvelope) -> Array[(Int, Int)] {
  // (桶号 times, 该桶条目数)
  let out : Array[(Int, Int)] = []
  match env {
    MaiduiduiEnvelope::Raw(j) => {
      let buckets = match j {
        @jsonlib.Json::Array(a) => a
        @jsonlib.Json::Object(m) =>
          match data_array_of(m) {
            Some(a) => a
            None => []
          }
        _ => []
      }
      for b in buckets {
        match b {
          @jsonlib.Json::Object(bm) => {
            let t = match bm.get("times") {
              Some(@jsonlib.Json::Number(n, ..)) => n.to_int()
              _ => 0
            }
            let c = match bm.get("barrageList") {
              Some(@jsonlib.Json::Array(list)) => list.length()
              _ => 0
            }
            out.push((t, c))
          }
          _ => ()
        }
      }
    }
    _ => ()
  }
  out
}
