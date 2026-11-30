// 西瓜视频（xigua / ixigua.com）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包）。
//
// == 探测义务落点：官网前端 JS + 官方 APK + 线上真实响应/GitHub 调研四方核对 ==
// 依据（2026-11-30，详见仓库外 xigua-research/）：
//
// 1) **无公开弹幕 API 文档 / 无开放平台**：www.ixigua.com 对 curl 返回 TTWID 质询页，
//    open./developer.ixigua.com TLS 失败，字节/抖音/头条开放平台均无西瓜弹幕接口。
//    JSON 端点 `GET https://api.ixigua.com/vapp/danmaku/list/v1/?item_id&start_time&
//    end_time&format=json` 匿名可用无签名，毫秒时间窗（不传只返回开头 32 秒），
//    `count` 常大于 `data.length`。前端实际走 `/vpc_danmaku/list/v1/`（32 秒窗口、
//    `aid=1768,app_name=video_ixigua,format=json`）。
// 2) **官方 Web（pc-3004.pretty.js:4394-4404）只读** `danmaku_id/text/offset_time/
//    digg_count/action_status/parent_danmaku_id/user_info.user_id`；引擎 danmu.js
//    （engine-6961.pretty.js:1147）只认字符串 mode="top"/"bottom"，其余一律滚动；
//    字号(20/25/28/30)、透明度、速度、显示区域全是用户全局设置；发送时
//    `color_type=0,input_type=0,position_type=0` 硬编码 → **Web 恒滚动**。
// 3) **官方 APK 9.8.2（com.ss.android.article.video，ByteDance 签名，未加固）**：
//    PB 生成类 `VideoDanmaku$Danmaku` 23 字段 + Gson 模型 `VideoDanmakuData` 互证；
//    `text_color` 是 `0xRRGGBB` 字符串、`text_scale` 是 float 且**渲染层无消费点**、
//    `score` double、`alpha/speed` 只在全局设置响应；`XGDanmakuDataBuildFactory
//    .java:163` 只有 `position_type==1 降级为 2` 分支，枚举值被编译期内联，
//    线上 2297 条全为 0。PB 分页端点 `/vapp/danmaku/page_list/v1/` 实测可用
//    （format=proto → application/x-protobuf，50 条/页 + next_offset_time 游标）。
// 4) **社区实现只作数据获取参考**：danmu_api 只取 3 字段、CCZJ 多取 text_color，
//    两者 mode/size 均硬编码，不参与语义裁决。v2 `ani-uni/dan-any` main 全历史
//    grep xigua/西瓜/ixigua 零命中，无 v2 映射可继承。
//
// == 字段去向总表（JSON 与 PB 同构）==
//
// | JSON key / PB tag | v3 标准侧 | 扩展 |
// |---|---|---|
// | `danmaku_id` (1) | record.id + source_danmaku.id + origin 材料 | xigua.raw |
// | `text` (3) | content.body.Text（原文，不 trim） | xigua.raw |
// | `offset_time` (4) 毫秒串 | time.position_ms | xigua.raw |
// | `text_color` (10) `0xRRGGBB` | appearance.font.color_argb（补 FF alpha） | xigua.raw |
// | `user_info.user_id` (8.1) | author.id{domain="xigua"} | xigua.author + raw |
// | `position_type` (15) | 恒 PLACEMENT_SCROLL_RTL | xigua.raw（不做社区/未证实映射） |
// | `gradient_colors` (20) | 首色与 text_color 同值不重复投影；多色不进标准语义 | xigua.raw + FieldLoss |
// | `digg_count`(5)/`bury_count`(6)/`score`(14)/`action_status`(9)/`text_scale`(11)/`duration`(12) | — | xigua.signals + raw |
// | `parent_danmaku_id`(23)/`avatarTag`(18)/`couplet_info`(22)/`danmakuType`(19)/`skin_type`/`collision_type`/`move_type` | — | xigua.raw + signals |
// | 根 `start_time/end_time/count/base_resp`（或 `has_more/next_offset_time`） | — | xigua.doc + 信封原键序 |
// | 发送时间 | **无**（响应无此字段） | 不伪造 |
//
// 明确不进标准语义：
// 1. `position_type` 官方 Web 不读、APK 枚举未证实、线上全 0 → 不猜位置、不兼容社区。
// 2. `text_scale` APK 渲染层无消费点、Web 字号是全局设置 → 不发 size_px。
// 3. `score`/`digg_count`/`bury_count` 无官方权重公式 → 不发 WeightSignal。
// 4. `parent_danmaku_id` 官方 Web 只作 UI 回复标记、引擎不消费 → 不建 DanmakuRelation。
// 5. `alpha`/`speed`/`fontSize` 是全局设置，不在单条弹幕模型 → 不发 opacity/size。
// 6. 高级类型（danmakuType 6/couplet/avatarTag）只在 APK 工厂有分支、Web 不读、
//    线上样本全 0 → 只保留原始字段，不进 TAG_ADVANCED（避免编造渲染语义）。

///|
/// 来源平台命名空间
pub const XIGUA_PLATFORM : String = "xigua"

///|
/// uint32 毫秒上限（约 49.7 天）
const POSITION_MS_MAX : Int64 = 4294967295L

///|
/// 整条原始 item / PB message 的原始字段（JSON 原值 / PB 字段编号→值串）
pub const XIGUA_EXT_RAW : String = "xigua.raw"

///|
/// 命名镜像信号：digg_count/bury_count/score/action_status/text_scale/duration/...
pub const XIGUA_EXT_SIGNALS : String = "xigua.signals"

///|
/// user_info 其余字段（name/头像/粉丝/VIP 等）
pub const XIGUA_EXT_AUTHOR : String = "xigua.author"

///|
/// envelope 级元数据（根键序 + 非条目字段）
pub const XIGUA_EXT_DOC : String = "xigua.doc"

///|
/// 畸形/无法构造记录的条目（按原始 Ordinal 存，导出合并）
pub const XIGUA_EXT_SKIPPED : String = "xigua.skipped"

///|
/// 反向转换器内嵌还原标记
pub const XIGUA_EXT_RESTORED : String = "xigua.restored_carrier"

///|
/// 内嵌载体字段名（per-item JSON key / PB 字段 1000）
pub const XIGUA_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记值（PB 字段 1001 写此值）
pub const XIGUA_LOSSY_FLAG : String = @dan_any.LOSSY

// ---------------------------------------------------------------------------
// 毫秒时间：十进制毫秒串 → uint32 position_ms
// ---------------------------------------------------------------------------

///|
/// 手扫十进制非负整数，溢出返回 None（不经 Double）。
fn digits_to_i64(s : String) -> Int64? {
  let t = s.trim()
  if t == "" {
    return None
  }
  let mut v : Int64 = 0L
  for ch in t {
    let code = ch.to_int()
    if code < 0x30 || code > 0x39 {
      return None
    }
    v = v * 10L + (code - 0x30).to_int64()
    if v > 9007199254740992L {
      return None
    }
  }
  Some(v)
}

///|
/// 毫秒串/毫秒数字 → uint32 position_ms。先按 Int64 上限判断再转，负数/超界→None。
pub fn offset_ms_to_position_ms(raw : String) -> UInt32? {
  match digits_to_i64(raw) {
    Some(ms) =>
      if ms >= 0L && ms <= POSITION_MS_MAX {
        Some(ms.to_uint())
      } else {
        None
      }
    None => None
  }
}

///|
/// Int64 毫秒 → uint32 position_ms（同一边界判断）。
pub fn offset_i64_to_position_ms(ms : Int64) -> UInt32? {
  if ms >= 0L && ms <= POSITION_MS_MAX {
    Some(ms.to_uint())
  } else {
    None
  }
}

///|
/// uint32 position_ms → 十进制毫秒串。
pub fn position_ms_to_offset(ms : UInt32) -> String {
  ms.to_int64().to_string()
}

// ---------------------------------------------------------------------------
// 颜色：0xRRGGBB ↔ ARGB
// ---------------------------------------------------------------------------

///|
/// 单个 hex 字符 → nibble；非法返回 None。
fn hex_nibble(ch : Char) -> Int? {
  let c = ch.to_int()
  if c >= 0x30 && c <= 0x39 {
    Some(c - 0x30)
  } else if c >= 0x61 && c <= 0x66 {
    Some(c - 0x61 + 10)
  } else if c >= 0x41 && c <= 0x46 {
    Some(c - 0x41 + 10)
  } else {
    None
  }
}

///|
/// `0xRRGGBB` / `RRGGBB`（大小写不敏感）→ 0xFFRRGGBB；空串/非法→None。
/// 官方 Web 不解析颜色，CCZJ 取 text_color 去 0x 后按 16 进制解析（灰白/红常见）。
pub fn text_color_to_argb(s : String) -> UInt32? {
  let t = if s.starts_with("0x") || s.starts_with("0X") {
    s.substring(start=2,)
  } else {
    s
  }
  if t.length() != 6 {
    return None
  }
  let mut value : UInt32 = 0U
  for ch in t {
    match hex_nibble(ch) {
      Some(n) => { value = value * 16U + n.reinterpret_as_uint() }
      None => return None
    }
  }
  Some(4278190080U + value)
}

///|
/// ARGB → 小写 `0xrrggbb`（不含 alpha，alpha 恒 FF）。
pub fn argb_to_text_color(argb : UInt32) -> String {
  let rgb = argb & 0xFFFFFFU
  let digits : Array[Char] = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f']
  let mut out = ""
  for shift in [20, 16, 12, 8, 4, 0] {
    let nibble : Int = ((rgb >> shift) & 0xFU).reinterpret_as_int()
    out = out + digits[nibble].to_string()
  }
  "0x" + out
}

// ---------------------------------------------------------------------------
// 位置：恒滚动
// ---------------------------------------------------------------------------

///|
/// 西瓜 Web/APK 官方口径：单条弹幕恒 SCROLL_RTL（不读 position_type）。
pub fn placement_scroll() -> @v3.Placement {
  @v3.Placement::PLACEMENT_SCROLL_RTL
}

// ---------------------------------------------------------------------------
// dan_any 反向转换器载体（转发 core 唯一归属处）
// ---------------------------------------------------------------------------

///|
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult raise {
  @dan_any.decode_embedded(input)
}

///|
pub fn encode_dan_any(r : @v3.DanmakuRecord) -> String raise {
  @dan_any.encode_embedded(r)
}

///|
pub fn is_upgrade_lossy(o : @v3.OriginRecord) -> Bool {
  @dan_any.is_upgrade_lossy(o)
}

///|
pub type ClientInfo = @dan_any.ClientInfo

///|
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}
