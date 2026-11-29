// 优酷（Youku）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）。
//
// == 探测义务落点：v2 源码 + 官方 APK + 官方网页弹幕组件 + 线上真实样本四方核对 ==
// 依据（2026-11-29，详见仓库外 youku-research/youku-api-research.md）：
// - v2 源码：git show main:src/adapters/youku.ts（YoukuAdapter / YoukuMetadata）
// - 官方 APK <PRIVATE_ANDROID_PACKAGE_3b1e043ce2b8bd84>
//   * j.f1.y0.e.o.e.e(int)：pos 4→顶部(5)、6→底部(4)、其余→滚动(1)
//   * j.f1.y0.f.e.a.a(...)：解析器读取的全部 propertis 键（**无 size、无 alpha**）
//   * com.youku.danmaku.data.dao.DanmakuList / CdnDanmaku：item 键模型
// - 官方网页弹幕组件 https://g.alicdn.com/pc-playpage-components/youku-barrage/0.3.0/index.js
//   * L.b 枚举：RightToLeft=3 / TopFixed=4 / BottomFixed=6 / StaticTime=4000
//   * prepareBarrage() 无条件 exec `danmuprop.pos = RightToLeft`（网页端全按滚动渲染）
//   * getLineHeight：字号档位 1→27、2→36、3→42、4→54
// - 线上真实样本（2026-11-29 实测，2591 条 / 8 个 mat 分片）
//
// == 载体形态：两条通道，同一 item 结构 ==
// 1) mtop：POST acs.youku.com/h5/mopen.youku.danmu.list/1.0/ → data.result 是 JSON 字符串
// 2) CDN：先 mtop.youku.danmu.common.refreshAccessToken 取 listUrl，再 GET {listUrl}&mat=N&grade=G
//    响应 data.list 是数组（无 createtime/ct/level/lid/ouid/status/type/uid2/ver，多 replies/showDigRank）
//
// == 已彻底排除 protobuf 载体（2026-11-29）==
// - APK 内无任何 .proto 文件（find -iname "*.proto" = 0）
// - GeneratedMessageLite 子类只有 com.google.protobuf.*（WKT）与
//   com.youku.smartpaysdk.proto.YKSmartPayECActionMsg（支付）
// - 故只做 youku-json，不做 youku-pb
//
// == 字段去向总表 ==
//
// | 源字段            | 类型         | v2 语义                    | v3 去向 |
// |------------------|--------------|----------------------------|---------|
// | playat           | number(ms)   | progress 直取              | DanmakuTime.position_ms（毫秒直取） |
// | createtime       | string       | new Date(replace " ","T")  | send_time（北京时区 UTC+8，nanos=0）；失败不置 |
// | content          | string       | 不过滤                     | content.body；空/纯空白跳过 + FieldLoss |
// | propertis.pos    | num/str      | **注释掉，一律 Normal**    | Placement（4→TOP、6→BOTTOM、其余→SCROLL_RTL） |
// | propertis.color  | num/str      | color ?? gradient[0] ?? 白 | FontStyle.color_argb（0xFF 前缀） |
// | propertis.size   | num/str      | 1→25/2→30/4→36（**自造**） | **不进 FontStyle**；原值 → youku.style.size |
// | propertis.alpha  | num/str      | 未映射                     | **不进 FontStyle**；原值 → youku.style.alpha |
// | extFields.voteUp | number       | ceil(log2(n+1))→1..10（自造）| **不发 WeightSignal**；原值 → youku.signals |
// | extFields.grade  | number       | 丢弃                       | youku.signals.grade |
// | extFields.aigc   | number       | 丢弃                       | youku.signals.aigc |
// | uid              | string       | uid \|\| ouid \|\| uid2    | Author.id{domain="youku"}（空→anonymous） |
// | ouid / uid2      | str / num    | 同上兜底                   | youku.raw（**不与 uid 合并**：实测 817 条 uid≠ouid） |
// | id               | number(int64)| 未保留                     | source_danmaku.id（Int64 全程） |
// | iid              | string       | 未用                       | MediaIdentifier.media_id |
// | aid              | number       | SOID 用 list[0].aid（错）  | youku.media.aid |
// | ct/level/lid/mat/status/type/ver/likeShow/showDigRank/replies | — | 丢弃 | youku.raw |
// | gradientColors / gradientColorPositions / color2 / colorId / flowLight* | — | 只存 gradient | youku.color |
// | skinType/skinId/skinAvatar/cosplayRoleId | — | 丢弃 | youku.skin + TAG_ADVANCED |
// | rootId/parentId/refId/replyFlag/replyId/replyUid/replyContent | — | 丢弃 | youku.reply（**不建 Relation**） |
// | effect/smks/dmflag/markSource/isBrandAdDanmu/svipStarry/bg*Dynamic/renderBackgroudUrl/dmfid/appVersion/stream | — | 丢弃 | youku.effect / youku.style |
//
// == 与 v2 的有意差异（用户 2026-11-29 定案）==
// 1. **不发 size_px**：官方 APK 解析器读的键里没有 `size`；网页组件里 `danmuprop.size` 命中 0。
//    字号完全由客户端本地设置决定（APK DanmakuConfig.l(float)：1/1.333/1.667/2 → 18/20/22/24；
//    网页 getLineHeight：1→27、2→36、3→42、4→54）。v2 的 25/30/36 无官方依据。
// 2. **不发 WeightSignal**：官方只有原始点赞计数 voteUp，无合成公式。
// 3. **pos 恢复官方映射**：v2 因"网页端强制滚动"注释掉了映射；v3 按服务端字段的权威解释
//    映射 TOP/BOTTOM（网页强制改写属渲染端策略，不改数据语义）。
// 4. **ouid/uid2 不与 uid 合并**：v2 的三段 `||` 兜底会把 817/2591 条的 ouid 吞成 uid。
// 5. **媒体标识用 iid（vid）而非首条 aid**：v2 用 `list[0].aid` 是空列表/多视频混排时的错误来源。

///|
/// 来源平台命名空间（v2 PlatformVideoSource.Youku = "youku"）
pub const YOUKU_PLATFORM : String = "youku"

///|
/// 默认颜色（v2 defaultUniDM.color = 0xffffff；官方发送 payload 恒发 16777215）
pub const YOUKU_DEF_COLOR : UInt32 = 16777215U

///|
/// 不透明掩码（ARGB 的 alpha 通道）
const ARGB_OPAQUE : UInt32 = 4278190080U

///|
/// 0xRRGGBB 上限
const RGB_MAX : Int64 = 16777215L

///|
/// 官方 pos → Placement（j.f1.y0.e.o.e.e(int)：4→顶部、6→底部、其余→滚动）
pub fn pos_to_placement(pos : Int) -> @v3.Placement {
  if pos == 4 {
    @v3.Placement::PLACEMENT_TOP
  } else if pos == 6 {
    @v3.Placement::PLACEMENT_BOTTOM
  } else {
    @v3.Placement::PLACEMENT_SCROLL_RTL
  }
}

///|
/// Placement → 官方 pos（优酷无逆向滚动，LTR 折叠成 3）
pub fn placement_to_pos(p : @v3.Placement) -> Int {
  match p {
    @v3.Placement::PLACEMENT_TOP => 4
    @v3.Placement::PLACEMENT_BOTTOM => 6
    _ => 3
  }
}

///|
/// playat（毫秒）→ position_ms（非负且不超 uint32 才有效）
pub fn playat_to_position_ms(v : Int64) -> UInt32? {
  if v >= 0L && v <= 4294967295L {
    Some(v.to_uint())
  } else {
    None
  }
}

///|
/// 优酷发送时间恒为北京时间（无夏令时），用固定 +08:00 而非 host 本地时区：
/// `local_zone()` 只在 native 目标可用，会破坏 js/wasm-gc 三目标一致性。
pub fn beijing_zone() -> @time.Zone raise {
  @time.fixed_zone("+08:00", 28800)
}

///|
/// `"YYYY-MM-DD HH:mm:ss"`（无时区，北京时间）→ Unix 秒。
/// 解析失败返回 None（不伪造发送时间，计划 §5.2）。
pub fn createtime_to_unix_secs(s : String) -> Int64? {
  if s.length() != 19 {
    return None
  }
  if s.get_char(4).unwrap_or('x') != '-' || s.get_char(7).unwrap_or('x') != '-' {
    return None
  }
  if s.get_char(10).unwrap_or('x') != ' ' || s.get_char(13).unwrap_or('x') != ':' {
    return None
  }
  if s.get_char(16).unwrap_or('x') != ':' {
    return None
  }
  let iso : String = [s.substring(start=0, end=10), "T", s.substring(start=11, end=19)].join("")
  let parsed : Result[@time.PlainDateTime, Error] = try {
    Ok(@time.PlainDateTime::from_string(iso))
  } catch {
    e => Err(e)
  }
  let pd = match parsed {
    Ok(pd) => pd
    Err(_) => return None
  }
  let zone : Result[@time.Zone, Error] = try {
    Ok(beijing_zone())
  } catch {
    e => Err(e)
  }
  let z = match zone {
    Ok(z) => z
    Err(_) => return None
  }
  let zoned : Result[@time.ZonedDateTime, Error] = try {
    Ok(@time.ZonedDateTime::from_plain(pd, zone=z))
  } catch {
    e => Err(e)
  }
  match zoned {
    Ok(zdt) => Some(zdt.to_unix_second())
    Err(_) => None
  }
}

///|
/// Unix 秒 → `"YYYY-MM-DD HH:mm:ss"`（北京时间，导出用）
pub fn unix_secs_to_createtime(secs : Int64) -> String? {
  let dt : Result[@time.ZonedDateTime, Error] = try {
    Ok(@time.unix(secs, zone=beijing_zone()))
  } catch {
    e => Err(e)
  }
  match dt {
    Ok(z) => {
      let s = z.to_string()
      // to_string 形态为 YYYY-MM-DDTHH:MM:SS[+08:00]
      if s.length() < 19 {
        None
      } else {
        Some([s.substring(start=0, end=10), " ", s.substring(start=11, end=19)].join(""))
      }
    }
    Err(_) => None
  }
}
// ---------------------------------------------------------------------------
// propertis 内嵌 JSON 解析
// ---------------------------------------------------------------------------

///|
/// 解析 `propertis` 内嵌 JSON 字符串。
/// 官方 APK 对解析失败是静默（catch + 打日志），本实现返回 None 让调用方记 FieldLoss，
/// 比静默成空对象更可追溯（v2 是 `.catch({})` 静默丢样式）。
pub fn read_propertis(raw : String) -> Map[String, @jsonlib.Json]? {
  if raw == "" {
    return None
  }
  let parsed : Result[@jsonlib.Json, Error] = try {
    Ok(@jsonlib.parse(raw))
  } catch {
    _ => Err(Failure("propertis parse failed"))
  }
  match parsed {
    Ok(@jsonlib.Json::Object(m)) => Some(m)
    _ => None
  }
}

///|
/// 读 propertis 里的整数字段。官方线上同一字段既有 number 也有十进制字符串
/// （实测原样样本：pos:"6"、size:"2"、color:"3662732"），两种都要接。
pub fn prop_int(p : Map[String, @jsonlib.Json], key : String) -> Int? {
  let v : Int64? = match p.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int64())
    Some(@jsonlib.Json::String(s)) => @json_ext.parse_int64_str(s)
    _ => None
  }
  match v {
    Some(n) => Some(n.to_int())
    None => None
  }
}

///|
/// 0xRRGGBB（number 或十进制字符串）→ 0xFFRRGGBB。越界/非数字/缺省 → None。
pub fn parse_color_argb(jv : @jsonlib.Json?) -> UInt32? {
  let rgb : Int64? = match jv {
    Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int64())
    Some(@jsonlib.Json::String(s)) => @json_ext.parse_int64_str(s)
    _ => None
  }
  match rgb {
    Some(n) =>
      if n >= 0L && n <= RGB_MAX {
        Some(ARGB_OPAQUE | n.to_uint())
      } else {
        None
      }
    None => None
  }
}

///|
/// 取渐变两端（元素可为 number 或十进制字符串；不足 2 个元素 → None）
pub fn parse_gradient_pair(
  p : Map[String, @jsonlib.Json],
) -> (UInt32, UInt32)? {
  let arr = match p.get("gradientColors") {
    Some(@jsonlib.Json::Array(a)) => a
    _ => return None
  }
  if arr.length() < 2 {
    return None
  }
  match (parse_color_argb(Some(arr[0])), parse_color_argb(Some(arr[1]))) {
    (Some(a), Some(b)) => Some((a, b))
    _ => None
  }
}

///|
/// 渐变判据：`gradientColors` 至少 2 个元素且两端不同。
/// APK 把 gradientColors 解进 BaseDanmaku.textColorArr 参与渲染。
pub fn is_gradient(p : Map[String, @jsonlib.Json]) -> Bool {
  match parse_gradient_pair(p) {
    Some(g) => g.0 != g.1
    None => false
  }
}

///|
/// 0xFFRRGGBB → 6 位小写 hex（优酷线上是十进制 number，导出产物需要 hex 时用）
pub fn format_hex6(c : UInt32) -> String {
  let digits : Array[Char] = [
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f',
  ]
  let mut out = ""
  for shift in [20, 16, 12, 8, 4, 0] {
    out = out + digits[((c >> shift) & 0xF).to_int()].to_string()
  }
  out
}

// ---------------------------------------------------------------------------
// 皮肤 / 回复 / 特效判据
// ---------------------------------------------------------------------------

///|
/// 皮肤判据：skinType 为 1 或 2，或 skinId > 0（官方渲染读 skinType + skinAvatar）
pub fn has_skin(p : Map[String, @jsonlib.Json]) -> Bool {
  match prop_int(p, "skinType") {
    Some(t) => t == 1 || t == 2
    None =>
      match prop_int(p, "skinId") {
        Some(id) => id > 0
        None => false
      }
  }
}

///|
/// 回复关系判据：任一回复键存在（官方无消费点，仅存扩展）
pub fn has_reply(p : Map[String, @jsonlib.Json]) -> Bool {
  for key in [
    "rootId",
    "parentId",
    "refId",
    "replyFlag",
    "replyId",
    "replyUid",
    "replyContent",
  ] {
    if p.contains(key) {
      return true
    }
  }
  false
}

///|
/// 特效判据：任一特效键存在
pub fn has_effect(p : Map[String, @jsonlib.Json]) -> Bool {
  for key in [
    "effect",
    "smks",
    "dmflag",
    "markSource",
    "isBrandAdDanmu",
    "svipStarry",
    "bgCenterDynamic",
    "bgFrontDynamic",
    "bgBehindDynamic",
    "renderBackgroudUrl",
    "flowLightColors",
    "flowLightColorsV2",
    "flowLightCircleColors",
  ] {
    if p.contains(key) {
      return true
    }
  }
  false
}

///|
/// 是否需 TAG_ADVANCED + content.body=Native（皮肤弹幕与特效弹幕都要特殊渲染）
pub fn needs_native(p : Map[String, @jsonlib.Json]) -> Bool {
  has_skin(p) || has_effect(p)
}

// ---------------------------------------------------------------------------
// 扩展载荷划分（每个键唯一归属，不重复不丢弃；未列出者兜底进 youku.raw）
// ---------------------------------------------------------------------------

///|
/// 未建模的原始字段（顶层未单独建模者 + propertis 未知键）
pub const YOUKU_EXT_RAW : String = "youku.raw"

///|
/// 原始评分信号（voteUp/grade/aigc）——不生成 WeightSignal（用户 2026-11-29 定案）
pub const YOUKU_EXT_SIGNALS : String = "youku.signals"

///|
/// 颜色与渐变（color/gradientColors/gradientColorPositions/color2/colorId/flowLight*）
pub const YOUKU_EXT_COLOR : String = "youku.color"

///|
/// 发送端样式（size/alpha/appVersion/stream）——size 与 alpha 不进 FontStyle
pub const YOUKU_EXT_STYLE : String = "youku.style"

///|
/// 皮肤与角色（skinType/skinId/skinAvatar/cosplayRoleId）
pub const YOUKU_EXT_SKIN : String = "youku.skin"

///|
/// 回复关系原始字段（rootId/parentId/refId/replyFlag/replyId/replyUid/replyContent）
pub const YOUKU_EXT_REPLY : String = "youku.reply"

///|
/// 特效与来源标记（effect/smks/dmflag/markSource/isBrandAdDanmu/svipStarry/
/// bg*Dynamic/renderBackgroudUrl/dmfid）
pub const YOUKU_EXT_EFFECT : String = "youku.effect"

///|
/// 媒体身份副本（aid/iid）——便于不依赖 OriginRecord 读取
pub const YOUKU_EXT_MEDIA : String = "youku.media"

///|
/// propertis 里未被任何专用载荷收下的键（如 pos、stroke、highlight、init_time…）。
/// 独立成载荷而不是并入 raw：raw 只放**顶层** item 键，导出侧 raw 回放会把这些
/// 内层键误写成顶层字段（真实样本每条都带 pos，一泄漏就整份产物结构失真）。
pub const YOUKU_EXT_PROP : String = "youku.prop"

///|
/// envelope 级文档元数据（code/cost/scm/extendData/count/api/ret/traceId 等）
pub const YOUKU_EXT_DOC : String = "youku.doc"

///|
/// 标记：该 origin 的标准语义来自 `dan_any` 内嵌载体（导出侧据此继续写载体）
pub const YOUKU_EXT_RESTORED : String = "youku.restored_carrier"

// ---------------------------------------------------------------------------
// 反向转换器载体（命名空间 dan_any，core 唯一归属的实现薄转发）
// ---------------------------------------------------------------------------

///|
/// 内嵌记录的 per-item JSON 载体字段名
pub const YOUKU_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// 内嵌 carrier 的有损标记串
pub const YOUKU_LOSSY_FLAG : String = @dan_any.LOSSY

///|
/// v1/v2 升级标记扩展（OriginRecord.extensions）
pub const YOUKU_UPGRADE_TIP_TYPE : String = @dan_any.UPGRADE_TIP_TYPE

///|
/// 反向转换器内嵌模式
#derive(Eq, Show)
pub(all) enum YoukuEmbedMode {
  Embed
  Lossy
}

///|
/// 内嵌解析结果（转发 core dan_any 同名类型）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析内嵌串（hex(DanmakuRecord) 或 "lossy"）；Restored 已复核 content_digest
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult raise {
  @dan_any.decode_embedded(input)
}

///|
/// 序列化标准弹幕记录为内嵌串
pub fn encode_dan_any(r : @v3.DanmakuRecord) -> String raise {
  @dan_any.encode_embedded(r)
}

///|
/// v1/v2 升级产物 + 运行时检出有损 → 反向导出必须带显式有损标记（§23）
pub fn is_upgrade_lossy(o : @v3.OriginRecord) -> Bool {
  @dan_any.is_upgrade_lossy(o)
}

///|
/// 产物客户端信息（转发 core dan_any.ClientInfo）
pub type ClientInfo = @dan_any.ClientInfo

///|
/// 当前实现的 transformer → 客户端信息（data=媒体编号 vid）
pub fn client_info(
  transformer : String,
  transformer_version : String,
  data : String,
) -> ClientInfo {
  @dan_any.ClientInfo::for_transformer(transformer, transformer_version, data)
}
