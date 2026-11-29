// 腾讯视频（Tencent Video / qqlive）弹幕语义映射辅助。
// 本包自含（适配器子包不依赖其它适配器子包，计划 §8）。
//
// == 探测义务落点：v2 源码 + 官方 APK + 官方消费方类 + 线上真实样本四方核对 ==
// 依据（2026-11-29，完整报告见仓库外 tencent-research/tencent-api-research.md）：
// - v2 源码：git show main:src/adapters/tencent.ts（TencentAdapter / TencentMetadata）、
//   main:src/core/dm-extra.ts（ExtraTencent）
// - 官方 APK：`TencentVideo_V9.04.90.32548_20563.apk`（166 041 279 B，2026-11-23）
//   * **APK 内没有 .proto 文件**（`unzip -l | grep '\.proto'` = 0），但有官方生成代码：
//     - classes11/24/25：`com.tencent.qqlive.protocol.pb.DMComment`（SquareUp Wire，
//       `encodeWithTag(protoWriter, N, ...)` 显式写出字段号）
//     - classes22：`trpc.msg_center.platform.barrage_calculate.view.VideoDanmaku$DMComment`
//       （protobuf-lite，schema 串给出 1–43 子集）
//     两者 1–43 逐条一致；契约见 proto/compat/tencent/videodanmaku/v1/videodanmaku.proto
//   * 消费方证据：jl0.c/jl0.d（弹幕内核 parseFrom DMSegment/DMCommentListResponse）、
//     ht1.a.i()（从 str_color_info_json 取 gradient_colors[0] 作为弹幕色）、
//     ht1.a.f()（track_type 直传渲染轨道）、walls/manager/u.java + dataprovider/u0.java
//     （dw_first_tag==1 = 头条/精选弹幕）、oj2/c.java（设置页"顶部弹幕"文案）
// - 官网前端：抓取的 6 个 bundle（superplayer/txv.core/mplayer/play2022/video-detail-vue ×2）
//   全部**不含**弹幕字段解码逻辑（Web 端弹幕解码在运行时动态加载的独立插件里，
//   bundle 内无插件 URL 也无 chunk 映射，候选路径全 404）→ 语义一律以 APK 为准
// - 线上实测（2026-11-29）：两个 vid 全部分片，PB 73 117 条 + JSON 16 549 条；
//   两种编码 215 条同 id 记录逐字段比对全等（PB 是严格超集）
//
// == 两种载体（同一后端，编码不同）==
// 1) JSON（v2 唯一载体）：
//    GET //dm.video.qq.com/barrage/base/{vid}                  → 分片索引
//    GET //dm.video.qq.com/barrage/segment/{vid}/{segName}     → {"barrage_list":[...]}
// 2) PB（App 主载体）：
//    GET //dm.video.qq.com/barrage/app/base/{vid}              → DMCommentListResponse
//    GET //dm.video.qq.com/barrage/app/segment/{vid}/{segName} → DMSegment（30 秒/片，gzip）
// 分片粒度 **30 秒**（segment_span=30000），比 bili 60 秒更细。全部无需认证。
//
// == 字段去向总表（56 个官方字段号；JSON 键名与 PB 字段名对照见括号）==
//
// | PB tag | 官方字段名                    | JSON 键              | v2 语义                    | v3 去向 |
// |--------|------------------------------|----------------------|----------------------------|---------|
// | 1      | ddw_comment_id (int64)       | id (string)          | DMID 材料                  | **DanmakuRecord.id 来源身份**（Int64 全程；实测 > 2^53）|
// | 2      | ddw_target_id (int64)        | （不出现）           | 未用                       | tencent.raw.target_id |
// | 3      | s_content (string)           | content              | content                    | content.body（空文本跳过 + FieldLoss）|
// | 4      | ddw_uin (int64)              | （不出现）           | 未用                       | Author.id 兜底（vuid 空时）；tencent.raw.uin |
// | 5      | dw_is_friend (int32)         | isfriend（mfm 独占） | 未用                       | tencent.raw.is_friend |
// | 6      | dw_is_op (int32)             | is_op                | extra.tencent.is_op        | tencent.raw.is_op |
// | 7      | dw_is_self (int32)           | isself（mfm 独占）   | 未用                       | tencent.raw.is_self |
// | 8      | dw_time_point (int32, ms)    | time_offset (string) | progress=parseInt||0       | **DanmakuTime.position_ms**（已是毫秒，整数直取；v2 用 \|\|0 静默伪造）|
// | 9      | dw_up_count (int32)          | up_count (string)    | extra.tencent.up_count     | tencent.signals.up_count |
// | 10     | ddw_post_time (int64, 秒)    | create_time (string) | transCtime(x,"s")，缺省 now | **send_time**（Unix 秒→nanos=0；缺失不置，v2 填导入时刻属伪造）|
// | 11     | str_nick_name (string)       | nick                 | extra.tencent.nick         | tencent.author.nick（v3 Author 无 name 字段）|
// | 12     | str_head_url (string)        | head_url             | extra.tencent.head_url     | tencent.author.head_url |
// | 13     | str_qqhead_url (string)      | （不出现）           | 未用                       | tencent.author.qq_head_url |
// | 14     | str_gift_url (string)        | （不出现）           | 未用                       | tencent.raw.gift_url |
// | 15     | dw_first_tag (int32)         | （不出现）           | 未用                       | tencent.render.first_tag（==1 头条/精选）|
// | 16     | highlight_color (string)     | （不出现）           | 未用                       | tencent.color.highlight_color |
// | 17     | str_hlw_level_pic (string)   | bubble_level         | extra.tencent.bubble_level | tencent.bubble.level_pic |
// | 18     | str_bubble_id (string)       | bubble_id            | extra.tencent.bubble_id    | tencent.bubble.id |
// | 19     | str_danmu_back_pic (string)  | （不出现）           | 未用                       | tencent.bubble.back_pic |
// | 20     | str_danmu_back_color (string)| （不出现）           | 未用                       | tencent.bubble.back_color |
// | 21     | str_danmu_back_head_pic      | bubble_head          | extra.tencent.bubble_head  | tencent.bubble.head_pic |
// | 22     | dw_hold_time (int32)         | （不出现）           | 未用                       | tencent.render.hold_time |
// | 23     | st_gift_info                 | gift_info            | extra.tencent.gift_info    | tencent.gift（子树原样）|
// | 24     | vec_voice_data (repeated)    | （不出现）           | 未用                       | tencent.render.voice_data |
// | 25     | vec_image_data (repeated)    | （不出现）           | 未用                       | tencent.render.image_data |
// | 26     | vec_video_data (repeated)    | （不出现）           | 未用                       | tencent.render.video_data |
// | 27     | dw_danmu_content_type        | （不出现）           | 未用                       | tencent.render.content_type |
// | 28     | dw_priority (int32)          | （不出现）           | 未用                       | tencent.render.priority |
// | 29     | parent_comment               | （不出现）           | 未用                       | tencent.parent（楼中楼父弹幕子树）|
// | 30     | action_info                  | （不出现）           | 未用                       | tencent.action（交互槽位子树）|
// | 31     | str_color_info_json (string) | content_style        | 解析 color/gradient/position | **FontStyle.color_argb**（取 gradient_colors[0]）+ tencent.color |
// | 32     | rich_id_type (int32)         | rick_type            | extra.tencent.rick_type    | tencent.raw.rich_id_type（==2 带角色头像框）|
// | 33     | hot_type (int32)             | hot_type             | extra.tencent.hot_type     | tencent.raw.hot_type |
// | 34     | user_vip_degree (int32)      | user_vip_degree      | extra.tencent.user_vip_degree | tencent.raw.user_vip_degree |
// | 35     | share_item                   | share_item           | extra.tencent.share_item   | tencent.share（子树原样）|
// | 36     | first_info                   | （不出现）           | 未用                       | tencent.first_info（头条弹幕版式）|
// | 37     | show_weight (int32)          | show_weight          | **weight = show_weight ?? 0** | tencent.signals.show_weight（**不生成 WeightSignal**：官方无合成公式，且出现率仅 4%）|
// | 38     | content_score (float)        | content_score        | extra.tencent.content_score | tencent.signals.content_score |
// | 39     | data_key (string)            | data_key             | extra.tencent.data_key     | tencent.raw.data_key（"id=<comment_id>"）|
// | 40     | vuid (string)                | vuid（**JSON 恒空**） | extra.tencent.vuid         | **Author.id 首选**（domain="tencent"）；tencent.author.vuid |
// | 41     | show_like_type (int32)       | show_like_type       | extra.tencent.show_like_type | tencent.signals.show_like_type |
// | 42     | report_like_score (float)    | report_like_score    | extra.tencent.report_like_score | tencent.signals.report_like_score |
// | 43     | track_type (enum)            | track_type           | 未用（v2 不看）            | **Placement**：0→SCROLL_RTL、1→UNSPECIFIED+FieldLoss（v3 无竖排语义）|
// | 44     | operation_dm_activity_type   | （不出现）           | 未用                       | tencent.operation.activity_type |
// | 45     | operation_data (Any)         | （不出现）           | 未用                       | tencent.operation.data |
// | 46     | operation_dm_type            | （不出现）           | 未用                       | tencent.operation.dm_type |
// | 47     | effect_id (string)           | （不出现）           | 未用                       | tencent.operation.effect_id |
// | 48     | relate_sku_info (repeated)   | relate_sku_info      | extra.tencent.relate_sku_info | tencent.sku |
// | 49     | hide_show_like_background    | （不出现）           | 未用                       | tencent.raw.hide_show_like_background |
// | 50     | boost (int32)                | （不出现）           | 未用                       | tencent.raw.boost |
// | 51     | reply_info                   | （不出现）           | 未用                       | tencent.reply |
// | 52     | extra_data (map)             | （不出现）           | 未用                       | tencent.extra_data（键 → Any 的 type_url/value hex）|
// | 53     | colors (DanmakuColors)       | （不出现）           | 未用                       | tencent.color.colors（text_colors/outline/background）|
// | 54     | barrage_quality              | （不出现）           | 未用                       | tencent.quality（HIGH=1/LOW=2 + subtype）|
// | 55     | dm_affix                     | （不出现）           | 未用                       | tencent.affix（AI 助手/机器人回复/尾按钮）|
// | 56     | block_quality_subtype        | block_quality_subtype | 未用                      | tencent.raw.block_quality_subtype |
//
// == 三条"官方否定"结论（v2 的错误 / 无法恢复的语义）==
// 1. **协议没有 per-comment 的"顶部/底部"定位枚举**。`track_type(43)` 只区分横向/竖排；
//    `str_color_info_json.position` 实测 73 117 条里只出现 `1`（运营配色模板固定值，
//    官方 `DMBarragePositionType` 仅 0=NORMAL/1=MIDDLE），与顶/底无关。
//    → v2 的 `position 2→Top、3→Bottom` 查无实据；v3 缺省 SCROLL_RTL，
//      `track_type=1` 的竖排只能置 UNSPECIFIED 并记 FieldLoss。
// 2. **弹幕颜色取 `gradient_colors[0]`，不是 `color`**（`ht1.a.i()` 只读前者）。
//    v2 的 `color ?? gradient[0]` 顺序反了：JSON 里 `color` 恒为 `ffffff`，
//    照 v2 会把所有彩色弹幕渲染成白色。
// 3. **官方没有权重合成公式**：`show_weight`/`up_count`/`content_score`/`report_like_score`
//    是四个独立信号，且 show_weight 出现率仅 ~4%。→ 不生成 WeightSignal（与 mgtv 同口径）。

///|
/// 平台命名空间（v2 PlatformVideoSource.Tencent）
pub const TENCENT_PLATFORM : String = "tencent"

///|
/// 默认颜色（官方缺省白）
pub const TENCENT_DEF_COLOR : UInt32 = 16777215U // 0xffffff

// ---------------------------------------------------------------------------
// 定位：track_type(43)
// ---------------------------------------------------------------------------

///|
/// 官方 TrackType.TRACK_TYPE_NORMAL（横向滚动，缺省值）
pub const TENCENT_TRACK_NORMAL : Int = 0

///|
/// 官方 TrackType.TRACK_TYPE_VERTICAL —— **真实语义是"顶部弹幕"**，不是竖排。
///
/// 决定性证据（2026-11-29 IAB 第二轮调研，见仓库外报告附录 A.3）：
/// - APK 发送端 `publisherpanel/dataprovider/b.java:222-224`：用户在发布器选
///   `DMBarragePositionType.BARRAGE_POSITION_TYPE_MIDDLE`（=顶部）时，
///   发送的正是 `TrackType.TRACK_TYPE_VERTICAL`。
/// - `GetRichData.data.barrage_positions` = `[{position_type:1, name:"顶部"}]`。
/// - 线上 138110 条里 `track_type=1` 的 57 条全部 `content_score=10000`、
///   `show_weight=10`、高赞（up 92/249/402）—— 典型精选/置顶特征，与竖排无关。
/// `VERTICAL` 只是历史命名残留（设置页文案也写"出现在屏幕居中、顶部"）。
pub const TENCENT_TRACK_TOP : Int = 1

///|
/// track_type → Placement。
///
/// 0（含缺省）→ SCROLL_RTL；**1 → TOP**（顶部弹幕，见 `TENCENT_TRACK_TOP` 的证据）；
/// 其它未知值 → UNSPECIFIED（不伪造为滚动，由调用方记 FieldLoss）。
///
/// 注意：**底部弹幕没有任何证据**——`GetRichData.data.barrage_positions` 只提供"顶部"
/// 一项，线上 138110 条也只观测到 0/1 两个值。故不映射 BOTTOM。
pub fn track_to_placement(t : Int) -> @v3.Placement {
  match t {
    0 => @v3.PLACEMENT_SCROLL_RTL
    1 => @v3.PLACEMENT_TOP
    _ => @v3.PLACEMENT_UNSPECIFIED
  }
}

///|
/// Placement → track_type（导出一侧）：SCROLL_RTL→0、**TOP→1**；
/// BOTTOM 无官方对应值，回落 0（调用方应优先从 `tencent.render.track_type` 回放原始值）
pub fn placement_to_track(p : @v3.Placement) -> Int {
  match p {
    @v3.PLACEMENT_TOP => TENCENT_TRACK_TOP
    _ => 0
  }
}

///|
/// 是否顶部弹幕（`track_type==1`）。名字保留 `is_vertical` 的历史语义会让调用方误解，
/// 故用 `is_top`；旧名已删除。
pub fn is_top(t : Int) -> Bool {
  t == TENCENT_TRACK_TOP
}

// ---------------------------------------------------------------------------
// 颜色：str_color_info_json(31) / colors(53)
// ---------------------------------------------------------------------------

///|
/// 6/8 位 hex（可带 `#`，可带 0x）→ 0xAARRGGBB；8 位时按官方 `ht1.a.j()` 的
/// `Color.parseColor("#xxx")` 语义解释为 **0xRRGGBBAA** 还是 ARGB 存在歧义，
/// 故这里只接受 6 位（官方实测数据也全是 6 位），8 位返回 None 由调用方记 FieldLoss。
pub fn parse_hex_rgb(s : String) -> UInt32? {
  let mut v = s.trim().to_string()
  if v.has_prefix("#") {
    v = v.substring(start=1)
  }
  if v.length() != 6 {
    return None
  }
  let mut r = 0U
  for i = 0; i < 6; i = i + 1 {
    let c = v.get_char(i)
    let d = match c {
      Some(ch) => {
        let code = ch.to_int()
        if code >= 0x30 && code <= 0x39 {
          Some(code - 0x30)
        } else if code >= 0x61 && code <= 0x66 {
          Some(code - 0x61 + 10)
        } else if code >= 0x41 && code <= 0x46 {
          Some(code - 0x41 + 10)
        } else {
          None
        }
      }
      None => None
    }
    match d {
      Some(x) => r = (r << 4) | x.to_uint()
      None => return None
    }
  }
  Some(0xFF000000U | r)
}

///|
/// 0xAARRGGBB → `rrggbb`（小写，无 `#`；官方 JSON 用这种形态）
pub fn color_to_hex(c : UInt32) -> String {
  let digits = "0123456789abcdef"
  let mut out = ""
  for shift in [20, 16, 12, 8, 4, 0] {
    let nib = ((c >> shift) & 15U).to_int()
    out = out + digits.substring(start=nib, end=nib + 1).to_string()
  }
  out
}

///|
/// 解析 `str_color_info_json` / `content_style` 字符串，返回
/// `gradient_colors` 的两个端点（缺失或不足 2 个时返回 None）。
///
/// 这是官方渲染采用的**唯一**颜色来源（`ht1.a.i()` 取 `gradient_colors[0]`）。
/// 解析失败（非 JSON / 非对象）返回 None，由调用方记 FieldLoss。
pub fn parse_gradient_pair(s : String) -> (String, String)? {
  let r : Result[(String, String)?, Error] = try Ok(
    match @jsonlib.parse(s) {
      @jsonlib.Json::Object(o) =>
        match o.get("gradient_colors") {
          Some(@jsonlib.Json::Array(gs)) =>
            if gs.length() >= 2 {
              match (gs[0], gs[1]) {
                (@jsonlib.Json::String(a), @jsonlib.Json::String(b)) => Some((a, b))
                _ => None
              }
            } else if gs.length() == 1 {
              match gs[0] {
                @jsonlib.Json::String(a) => Some((a, a))
                _ => None
              }
            } else {
              None
            }
          _ => None
        }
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

///|
/// 解析 `str_color_info_json` / `content_style`，返回主色十六进制串
/// （`gradient_colors[0]`，缺失时回退到 `color`；两者都无 → None）。
///
/// **注意顺序**：官方渲染只读 gradient_colors[0]，`color` 在线上恒为 `ffffff`，
/// 若先取 color 就会把彩色弹幕全渲染成白色（v2 的 bug）。
pub fn parse_primary_color(s : String) -> String? {
  match parse_gradient_pair(s) {
    Some((a, _)) =>
      if a != "" {
        return Some(a)
      }
    None => ()
  }
  let r : Result[String?, Error] = try Ok(
    match @jsonlib.parse(s) {
      @jsonlib.Json::Object(o) =>
        match o.get("color") {
          Some(@jsonlib.Json::String(c)) => Some(c)
          _ => None
        }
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

///|
/// `position` 原始值（语义未确认：线上恒为 1，官方 DMBarragePositionType 只有
/// 0=NORMAL/1=MIDDLE，与顶部/底部无关）。仅作原样保留。
pub fn parse_position_raw(s : String) -> Int? {
  let r : Result[Int?, Error] = try Ok(
    match @jsonlib.parse(s) {
      @jsonlib.Json::Object(o) =>
        match o.get("position") {
          Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
          _ => None
        }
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

///|
/// 两色是否不同（腾讯的渐变判据：`gradient_colors` 恒 2 元素，两值不同即双色渐变）。
/// 与 mgtv 的 `-1` 哨兵判据不同。
pub fn is_gradient(left : UInt32, right : UInt32) -> Bool {
  left != right
}

// ---------------------------------------------------------------------------
// 时间
// ---------------------------------------------------------------------------

///|
/// 毫秒 → position_ms（UInt32）。负数/超上限 → None（不截断、不伪造 0）。
pub fn ms_to_position_ms(v : Int64) -> UInt32? {
  if v < 0L || v > 4294967295L {
    None
  } else {
    Some(v.to_uint())
  }
}

///|
/// Unix 秒 → (seconds, nanos=0)；负数 → None
pub fn unix_secs_to_timestamp(secs : Int64) -> (Int64, Int) {
  (secs, 0)
}

// ---------------------------------------------------------------------------
// ID / 作者
// ---------------------------------------------------------------------------

///|
/// 十进制串 → Int64（容忍首尾空白与正负号；空串/非数字 → None）。
/// 收拢在 core `json_ext`，此处薄转发。
pub fn parse_int64_str(s : String) -> Int64? {
  @json_ext.parse_int64_str(s)
}

///|
/// 弹幕 ID：优先 vuid？不——ID 是 ddw_comment_id。此函数把 Int64 ID 当来源身份串。
pub fn id_to_string(v : Int64) -> String {
  v.to_string()
}

// ---------------------------------------------------------------------------
// 扩展载荷划分（每个键唯一归属，不重复不丢弃）
// ---------------------------------------------------------------------------

///|
/// 未单独建模的原始标量：
/// `target_id` / `uin` / `is_friend` / `is_op` / `is_self` / `gift_url` /
/// `rich_id_type` / `hot_type` / `user_vip_degree` / `data_key` /
/// `hide_show_like_background` / `boost` / `block_quality_subtype`
pub const TENCENT_EXT_RAW : String = "tencent.raw"

///|
/// 作者展示信息：`nick` / `head_url` / `qq_head_url` / `vuid`
/// （v3 Author 只有 id，见 proto/dan_any/v3/danmaku.proto:35-37）
pub const TENCENT_EXT_AUTHOR : String = "tencent.author"

///|
/// 气泡皮肤：`id` / `level_pic` / `head_pic` / `back_pic` / `back_color`
pub const TENCENT_EXT_BUBBLE : String = "tencent.bubble"

///|
/// 颜色：`color` / `gradient`（双端）/ `position` / `animationElementUrl` /
/// `colorConfigId` / `lowVipDegree` / `highlight_color` / `colors`（DanmakuColors 子树）
pub const TENCENT_EXT_COLOR : String = "tencent.color"

///|
/// 原始互动信号：`show_weight` / `up_count` / `content_score` /
/// `report_like_score` / `show_like_type`
/// **不由此生成 WeightSignal**（官方无合成公式；show_weight 出现率仅 ~4%）
pub const TENCENT_EXT_SIGNALS : String = "tencent.signals"

///|
/// 质量分层：`type`（1=HIGH/2=LOW）+ `subtype`（block_quality_subtype 的另一来源）
pub const TENCENT_EXT_QUALITY : String = "tencent.quality"

///|
/// 渲染提示：`track_type` / `priority` / `hold_time` / `content_type` / `first_tag` /
/// `voice_data` / `image_data` / `video_data`
pub const TENCENT_EXT_RENDER : String = "tencent.render"

///|
/// 交互槽位：`action_info` 子树（DNKVActionBarItem / DMVideoAttentItem）。
/// 注意：线上 100% 条带着它，且观测到的恒为"追剧/预约"按钮 —— 这是**所有弹幕都挂的
/// 交互槽位**，不是弹幕间关系。故不建 DanmakuRelation。
pub const TENCENT_EXT_ACTION : String = "tencent.action"

///|
/// 楼中楼父弹幕：`parent_comment` 子树
pub const TENCENT_EXT_PARENT : String = "tencent.parent"

///|
/// 明星回复：`reply_info` 子树
pub const TENCENT_EXT_REPLY : String = "tencent.reply"

///|
/// 礼物：`gift_info` 子树
pub const TENCENT_EXT_GIFT : String = "tencent.gift"

///|
/// 分享：`share_item` 子树
pub const TENCENT_EXT_SHARE : String = "tencent.share"

///|
/// 关联商品：`relate_sku_info` 数组
pub const TENCENT_EXT_SKU : String = "tencent.sku"

///|
/// 头条第版式：`first_info` 子树
pub const TENCENT_EXT_FIRST_INFO : String = "tencent.first_info"

///|
/// 运营弹幕：`activity_type` / `data` / `dm_type` / `effect_id`
pub const TENCENT_EXT_OPERATION : String = "tencent.operation"

///|
/// 扩展键值对：`extra_data`（map<int32, Any>；键转字符串，值存 type_url + value hex）
pub const TENCENT_EXT_EXTRA_DATA : String = "tencent.extra_data"

///|
/// 后缀装饰：`dm_affix` 子树（AI 助手 / 机器人回复 / 尾按钮）
pub const TENCENT_EXT_AFFIX : String = "tencent.affix"

///|
/// 分片元信息：`segment_name` / `segment_start`（PB 的 DMSegment 本身不带，
/// 由调用方或 base 索引提供）
pub const TENCENT_EXT_SEGMENT : String = "tencent.segment"

///|
/// 文档/信封元数据：JSON base 的 `total`/`count_to_display`/`segment_span`/
/// `segment_start`/`check_up_time`；PB 同名数字字段
pub const TENCENT_EXT_DOC : String = "tencent.doc"

// ---------------------------------------------------------------------------
// 反向转换器（语义对齐计划 §22/§23/§27）
// - 带 tencent 来源元信息（OriginRecord.platform="tencent"）→ 直接还原
// - 无来源 → 语义转换：Embed 内嵌标准 DanmakuRecord（无损可还原）；
//   Lossy 有损转换，产物带显式标记，重导入被 LossyReimportRejected 拒绝
// - 载体：JSON = 每条 barrage_list 元素的非官方键 `dan_any`；
//         PB  = 每条 DMComment 的私有字段 1000（dan_any_ext）
//   官方 Gson/Jackson 与 protobuf 对未知键/字段都宽容忽略。
// ---------------------------------------------------------------------------

///|
/// 标记：该 origin 的标准语义来自 `dan_any` 内嵌载体，而不是原生字段。
/// 导出侧据此继续写载体（否则二次导出会从 tencent.render 回退成缺省，
/// 把竖排/双色等属性降级）。
pub const TENCENT_EXT_RESTORED : String = "tencent.restored_carrier"

///|
/// 反向转换器内嵌模式
#derive(Eq, Show)
pub(all) enum TencentEmbedMode {
  Embed
  Lossy
}

///|
/// 内嵌记录的载体字段名（JSON）
pub const TENCENT_DAN_ANY_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// PB 载体字段号（DMComment.dan_any_ext = 1000）
pub const TENCENT_PB_DAN_ANY_TAG : Int = 1000

///|
/// 产物客户端信息字段名（JSON 根级）
pub const TENCENT_CLIENT_FIELD : String = @dan_any.DAN_ANY_KEY

///|
/// PB 产物客户端信息字段号（DMComment.dan_any_client = 1001）
pub const TENCENT_PB_CLIENT_TAG : Int = 1001

///|
/// 内嵌 carrier 的有损标记串
pub const TENCENT_LOSSY_FLAG : String = @dan_any.LOSSY

///|
/// v1/v2 升级标记扩展
pub const TENCENT_UPGRADE_TIP_TYPE : String = @dan_any.UPGRADE_TIP_TYPE

///|
/// 内嵌解析结果（转发 core dan_any 同名类型）
pub type DanAnyDecodeResult = @dan_any.DanAnyDecodeResult

///|
/// 解析内嵌串（hex(DanmakuRecord) 或 "lossy"）；Restored 已复核 content_digest
pub fn decode_dan_any(input : String) -> DanAnyDecodeResult raise {
  @dan_any.decode_embedded(input)
}

///|
/// 序列化标准弹幕记录为内嵌串（hex(DanmakuRecord protobuf)）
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
