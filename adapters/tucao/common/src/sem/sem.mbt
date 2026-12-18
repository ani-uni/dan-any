// 吐槽弹幕网（tucao / www.tucao.my）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包）。
//
// == 探测义务落点：官网前端 + 官方 APK + 线上真实响应 + 社区实现四方核对 ==
// 依据（2026-11-30，详见仓库外 tucao-research/tucao-api-research.md）：
//
// 1) **无公开弹幕 API 文档 / 无开放平台**：`/open`、`/developer` 301 回首页；
//    `api_v2/` 目录 403；`api_v2/list.php` 无 apikey 返回 `{"code":"-403","msg":"apikey error"}`。
//    弹幕只有一条通道：`GET /index.php?m=mukio&c=index&a=init&playerID={typeid}-{cid}-1-{pid}`
//    （无需登录/apikey，`r` 仅防缓存）。
//
// 2) **playerID 解析规则（HTTP 实测）**：第 1 段 typeid 与第 3 段固定 `1` **不参与查询**
//    （`11-` / `38-` / `999-` 返回字节完全相同）；cid 必须是纯数字（URL 里的 `h` 前缀要去掉，
//    否则站点把 `h4037020` 当列名触发 SQL 报错回显）；pid **0 基**（`pid=0` 就是第一分P）。
//
// 3) **XML 形态（4546/4546 条实测）**：
//      `<?xml version="1.0" encoding="utf-8"?><i><d p='时间,模式,字号,颜色,发送时间'>正文</d>\n...</i>`
//    `p` 恒 5 段；空池是 `...<i></i>`；正文是文本节点（实体需解码，实测有 `&lt;`）；
//    记录按 `p[4]` 发送时间升序返回（不是按出现时间）；无 ID / 作者 / 点赞 / 透明度。
//
// 4) **官网播放器（M_dplayer.min.js，2026-11-15 版）**：
//      `var r=["right","right","top","bottom"]; type = r[p[1]] || r[1];`
//    → **0/1=滚动、2=顶部、3=底部，≥4 回退滚动**；发送端把 right/top/bottom 反向写成 1/2/3。
//    `p[2]` 字号解析后**从不使用**（全文件仅 1 处赋值）；`p[3]` 十进制 RGB → `#rrggbb`；
//    `p[4]` 只用于弹幕池排序/展示。
//
// 5) **官方 APK（me.sweetll.tucao v2.0.4，未加壳）**：`TucaoDanmukuParser` 把 `p[1]`
//    原样传给 DanmakuFlameMaster 的 `DanmakuFactory.createDanmaku()`，工厂只认
//    **1=R2L / 4=底部 / 5=顶部 / 6=L2R / 7=特殊，2/3 返回 null 被静默丢弃**。
//    `p[2]` 真正参与渲染（`textSize = p[2] * (density - 0.6)`）；`p[3]` 颜色 OR 上
//    0xFF000000；`p[4]` 完全不读。App 发送端默认 `mode=1,size=25,color=16777215`。
//
// 6) **社区实现**：danmu_api 完全不支持 tucao（全仓 0 命中）；v2 dan-any 只有平台枚举。
//    `azazo1/tucao`（Flutter）与 `dvc890/TucaoHarmony`（ArkTS）都按 bilibili 习惯写
//    1/4/5/6/7，并且**发送时只发 mode=1**；它们既没有实现 2/3，也不能作为 2/3 的依据。
//
// == 语义裁决 ==
// 2/3 与 4/5 是两套命名、互不重叠，各自在自己的生产者生态里语义唯一，因此做并集映射：
//   1→SCROLL_RTL、2→TOP、3→BOTTOM（官网 Web 发送端/渲染端）
//   4→BOTTOM、5→TOP、6→SCROLL_LTR、7→Native+ADVANCED（APK 工厂 / bilibili 习惯）
//   0→SCROLL_RTL（Web `r[0]`）、其它→SCROLL_RTL+FieldLoss
// 跨生态的值（2/3 与 4–7）在对方客户端里渲染不同，逐条记 FieldLoss 保留歧义；
// 原始 mode 永远原样进 `tucao.raw`，导出优先回放原值。
//
// == 字段去向总表 ==
//
// | 源字段 | 形态 | v3 标准侧 | 扩展 |
// |---|---|---|---|
// | `p[0]` | 秒，≤1 位小数 | time.position_ms（十进制精确 ×1000） | tucao.raw.p |
// | `p[1]` | 0–7 | appearance.placement（上表） | tucao.raw.p |
// | `p[2]` | 逻辑字号（25/27/18） | font.size_px | tucao.raw.p |
// | `p[3]` | 十进制 `0xRRGGBB` | font.color_argb（补 FF alpha） | tucao.raw.p |
// | `p[4]` | Unix 秒 | send_time（nanos=0；0/非法为 None） | tucao.raw.p |
// | 正文 | XML 文本节点 | content.text（原样，不 trim） | — |
// | 文档 | `<i>` 根 | —（无媒体 ID） | tucao.doc（playerID/条数） |
//
// == 明确不进标准语义 ==
// 1. **无单条 ID / 作者 ID**：record.id 由 Provider 生成；`source_danmaku.id` 同 record.id，
//    `author` 不伪造；media_id 由调用方注入（建议直接传 playerID）。
// 2. **不发 WeightSignal**：格式没有点赞/权重字段。
// 3. **不发 opacity/bold**：透明度是播放器级设置，不是单条字段。
// 4. **位置不默认折叠**：2/3（官网口径）与 4/5（App 口径）都保留，见上表。
// 5. **空正文跳过**：官网前端跳过空 `innerText`，`validate_record` 也拒绝空文本；
//    原始字节仍由附件完整保留，记 FieldLoss。

// ---------------------------------------------------------------------------
// 平台常量
// ---------------------------------------------------------------------------

///|
/// 来源平台命名空间（品牌名，不随官网域名变化）
pub const TUCAO_PLATFORM : String = "tucao"

///|
/// 适配器/转换器实现版本
pub const TUCAO_ADAPTER_VERSION : String = "0.1.0"

///|
/// 官方默认白色（十进制 RGB，App `sendDanmu` 默认值）
pub const TUCAO_DEFAULT_COLOR : UInt32 = 16777215U // 0xffffff

///|
/// 官方默认字号（App `sendDanmu` / 本地回显都用 25）
pub const TUCAO_DEFAULT_SIZE : UInt32 = 25U

///|
/// 官方的 RGB 颜色上限（p[3] 实测全部 ≤ 0xFFFFFF）
const TUCAO_RGB_MAX : Int64 = 16777215L

// ---------------------------------------------------------------------------
// 模式
// ---------------------------------------------------------------------------

///|
/// p[1] → v3 Placement（并集口径见包头注释）。
/// 7/未知 → UNSPECIFIED（7 还会另加 Native + TAG_ADVANCED）。
pub fn mode_to_placement(mode : Int32) -> @v3.Placement {
  match mode {
    0 | 1 => @v3.Placement::PLACEMENT_SCROLL_RTL
    2 | 5 => @v3.Placement::PLACEMENT_TOP
    3 | 4 => @v3.Placement::PLACEMENT_BOTTOM
    6 => @v3.Placement::PLACEMENT_SCROLL_LTR
    7 => @v3.Placement::PLACEMENT_UNSPECIFIED
    // 未知值：官网 Web 渲染表回退 r[1]（滚动），官方 App 丢弃；按滚动处理并记 FieldLoss
    _ => @v3.Placement::PLACEMENT_SCROLL_RTL
  }
}

///|
/// 跨生态歧义说明（非 1 值时给出人读原因；1 返回 None）。
/// 这些值在官网 Web 与官方 App 之间渲染不同，逐条记 FieldLoss。
pub fn mode_cross_ecosystem_note(mode : Int32) -> String? {
  match mode {
    1 => None
    0 =>
      Some(
        "mode=0 仅在 Web 渲染表里存在（视为滚动），发送端从不产生",
      )
    2 =>
      Some(
        "mode=2 是 tucao 官网的顶部语法；官方 App 的 DanmakuFlameMaster 不认 2（整条丢弃）",
      )
    3 =>
      Some(
        "mode=3 是 tucao 官网的底部语法；官方 App 的 DanmakuFlameMaster 不认 3（整条丢弃）",
      )
    4 =>
      Some(
        "mode=4 是 bilibili/官方 App 的底部语法；官网 Web 渲染表不含 4，按滚动渲染",
      )
    5 =>
      Some(
        "mode=5 是 bilibili/官方 App 的顶部语法；官网 Web 渲染表不含 5，按滚动渲染",
      )
    6 =>
      Some(
        "mode=6 是 bilibili/官方 App 的从左到右语法；官网 Web 渲染表不含 6，按右到左渲染",
      )
    7 =>
      Some(
        "mode=7 是 bilibili/官方 App 的特殊弹幕；官网 Web 渲染表不含 7，按滚动渲染",
      )
    _ => Some("未知 mode，官网 Web 回退滚动、官方 App 丢弃")
  }
}

///|
/// v3 Placement → tucao wire mode（导出方向）。
/// 目标格式是 tucao，因此顶部/底部写官网自己发送端的 2/3（不是 bilibili 的 5/4）。
pub fn placement_to_mode(p : @v3.Placement) -> Int32 {
  match p {
    @v3.Placement::PLACEMENT_SCROLL_RTL => 1
    @v3.Placement::PLACEMENT_SCROLL_LTR => 6
    @v3.Placement::PLACEMENT_TOP => 2
    @v3.Placement::PLACEMENT_BOTTOM => 3
    @v3.Placement::PLACEMENT_UNSPECIFIED => 1
    @v3.Placement::Unknown(_) => 1
  }
}

// ---------------------------------------------------------------------------
// 时间
// ---------------------------------------------------------------------------

///|
/// 十进制秒 → 毫秒（最近毫秒，半值远离零）。
/// p[0] 实测最多 1 位小数；实现接受任意位数（第 4 位起用于舍入）。
/// 负数 / 空串 / 非数字 / 超出 UInt32 毫秒范围 → None（不伪造）。
pub fn parse_decimal_seconds_ms(raw : String) -> UInt32? {
  let t = raw.trim().to_owned()
  if t == "" {
    return None
  }
  let mut i = 0
  let len = t.length()
  // 符号：负值不接受（时间轴不允许负位置）
  match t.get_char(0) {
    Some('+') => i = 1
    Some('-') => return None
    _ => ()
  }
  let mut int_part : Int64 = 0L
  let frac_digits : Array[Int32] = []
  let mut seen_dot = false
  let mut int_digits = 0
  while i < len {
    match t.get_char(i) {
      Some('.') => if seen_dot { return None } else { seen_dot = true }
      Some(c) if c >= '0' && c <= '9' =>
        if seen_dot {
          frac_digits.push(c.to_int() - 48)
        } else {
          let digit = (c.to_int() - 48).to_int64()
          if int_part > 429496L ||
            (int_part == 429496L && digit > 7L) {
            return None
          }
          int_part = int_part * 10L + digit
          int_digits += 1
        }
      _ => return None
    }
    i += 1
  }
  if int_digits == 0 && frac_digits.length() == 0 {
    return None
  }
  // 秒部分上界：UInt32 毫秒 ≈ 4294967 秒
  if int_part > 4294967L {
    return None
  }
  let mut ms = int_part * 1000L
  let mut k = 0
  while k < frac_digits.length() {
    if k < 3 {
      let mul = match k {
        0 => 100L
        1 => 10L
        _ => 1L
      }
      ms = ms + frac_digits[k].to_int64() * mul
    } else if k == 3 && frac_digits[k] >= 5 {
      ms = ms + 1L
    }
    k += 1
  }
  if ms < 0L || ms > 4294967295L {
    None
  } else {
    Some(ms.to_uint())
  }
}

///|
/// 毫秒 → tucao p[0]（秒；最多 3 位小数，去尾零）。
/// 329900 → "329.9"；3500000 → "3500"；1234 → "1.234"。
pub fn format_ms_seconds(ms : UInt32) -> String {
  let sec = ms / 1000U
  let rem = ms % 1000U
  if rem == 0U {
    return sec.to_string()
  }
  let mut frac = rem.to_string()
  while frac.length() < 3 {
    frac = "0" + frac
  }
  while frac.length() > 0 && frac.get_char(frac.length() - 1) == Some('0') {
    frac = frac[:frac.length() - 1].to_owned()
  }
  "\{sec}.\{frac}"
}

///|
/// Unix 秒 → protobuf Timestamp（秒级源，nanos=0；0/负值由调用方判为未知）
pub fn ts_from_seconds(sec : Int64) -> @protobuf.Timestamp {
  { seconds: sec, nanos: 0, }
}

// ---------------------------------------------------------------------------
// 颜色
// ---------------------------------------------------------------------------

///|
/// 十进制 RGB 字符串 → UInt32（0..0xFFFFFF）；空/非数字/越界 → None。
pub fn parse_rgb_decimal(raw : String) -> UInt32? {
  let t = raw.trim().to_owned()
  if t == "" {
    return None
  }
  let mut i = 0
  match t.get_char(0) {
    Some('-') => return None
    Some('+') => i = 1
    _ => ()
  }
  let mut v : Int64 = 0L
  while i < t.length() {
    match t.get_char(i) {
      Some(c) if c >= '0' && c <= '9' => {
        let digit = (c.to_int() - 48).to_int64()
        if v > TUCAO_RGB_MAX / 10L ||
          (v == TUCAO_RGB_MAX / 10L && digit > TUCAO_RGB_MAX % 10L) {
          return None
        }
        v = v * 10L + digit
      }
      _ => return None
    }
    i += 1
  }
  Some(v.to_uint())
}

///|
/// RGB → ARGB（不透明）
pub fn rgb_to_argb(rgb : UInt32) -> UInt32 {
  0xFF000000U | rgb
}

///|
/// ARGB → RGB
pub fn argb_to_rgb(argb : UInt32) -> UInt32 {
  argb & 0x00FFFFFFU
}

// ---------------------------------------------------------------------------
// 扩展载荷
// ---------------------------------------------------------------------------

///|
/// 文档级信息：playerID 原串 + 原始条数（XML 自身不含媒体 ID）
pub const TUCAO_EXT_DOC : String = "tucao.doc"

///|
/// 逐条原始 p 属性（导出时原生回放的权威来源）
pub const TUCAO_EXT_RAW : String = "tucao.raw"

///|
/// 反向转换器内嵌还原标记（由本适配器还原出的记录）
pub const TUCAO_EXT_RESTORED : String = "tucao.restored_carrier"

///|
/// 内嵌载体字段名（per-record XML 属性）
pub const TUCAO_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 有损标记值
pub const TUCAO_LOSSY_FLAG : String = @dan_any.LOSSY

///|
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 无 tucao 来源记录的语义转换模式（反向转换器）
#derive(Eq, Debug)
pub(all) enum TucaoEmbedMode {
  /// 内嵌 hex(DanmakuRecord)，重导入经 content_digest 复核无损还原
  Embed
  /// 有损转换，产物带 dan_any="lossy"，重导入被拒绝
  Lossy
  /// 纯原生输出，不写任何 dan_any 载体
  Pure
}

///|
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult {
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
