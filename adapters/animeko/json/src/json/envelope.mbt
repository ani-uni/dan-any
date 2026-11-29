// animeko 弹幕 JSON 的两种容器判别与条目提取。
//
// 官方只有一种线格式：GET /v1/danmaku/{episodeId} → {"danmakuList":[...]}。
// 用户也可能只保存 danmakuList 的内容（裸数组），故两种都接受。
//
// detect 强签名：
// - envelope：顶层对象含 `danmakuList` 且其值为数组
// - 裸数组：顶层数组，且**任一**对象元素含 `danmakuInfo` 对象
//   扫描而非只看 arr[0]：官方数据混入非对象元素不该让整份文件失去识别。
//
// 互不误判依据：`danmakuList` 在 9 个既有适配器里零出现；裸数组分支要求
// `danmakuInfo` 为对象，与 artplayer([{text,time,mode,color,…}]) 与
// dplayer([[time,type,color,…]]) 均不重叠。

///|
/// 两种输入容器（条目数组已提取）
pub(all) enum Container {
  /// 官方响应 {"danmakuList":[...]}
  Envelope(Array[@jsonlib.Json])
  /// 裸数组 [...]
  Bare(Array[@jsonlib.Json])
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
/// 数组中是否有对象元素含 `danmakuInfo` 对象
fn has_danmaku_info(arr : Array[@jsonlib.Json]) -> Bool {
  for item in arr {
    match item {
      @jsonlib.Json::Object(o) =>
        match o.get("danmakuInfo") {
          Some(@jsonlib.Json::Object(_)) => return true
          _ => continue
        }
      _ => continue
    }
  }
  false
}

///|
/// 判别容器并提取条目数组
pub fn detect_container(bytes : Bytes) -> Container? {
  match parse_json_opt(bytes) {
    Some(@jsonlib.Json::Object(root)) =>
      match root.get("danmakuList") {
        Some(@jsonlib.Json::Array(arr)) => Some(Container::Envelope(arr))
        _ => None
      }
    Some(@jsonlib.Json::Array(arr)) =>
      if has_danmaku_info(arr) {
        Some(Container::Bare(arr))
      } else {
        None
      }
    _ => None
  }
}

///|
/// 从容器取出条目数组
pub fn items_of(c : Container) -> Array[@jsonlib.Json] {
  match c {
    Container::Envelope(a) => a
    Container::Bare(a) => a
  }
}
