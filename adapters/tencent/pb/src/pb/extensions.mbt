// 腾讯视频 PB 适配器的扩展载荷构建。
//
// == 设计要点：嵌套结构存 protobuf 原始字节 ==
// 官方 DMComment 有 20+ 个嵌套 message，且绝大多数字段语义未经确认
// （`DMPoster` 27 字段、`DMVideoAttentItem` 15 字段、`ShareItem` 21 字段……）。
// 逐一建模成 JSON 既冗长又容易把字段号写错；而**存 protobuf 原始字节**则：
//   * 已知字段零信息损失（未知枚举值、浮点精度原样）；**未知 protobuf 字段
//     仍会被 runtime decode 跳过**（与 core 的既定事实一致），由整段
//     EXACT_BYTE 附件兜底，而不是靠本扩展载荷
//   * 导出时直接写回已知字段，往返严格无损
//   * 不依赖我们对嵌套字段语义的猜测
// 所以除标量外，所有嵌套/repeated/map 都走 `hex(<protobuf bytes>)`。
//
// 标量进各专用载荷（JSON 形态，便于人与工具阅读）：
//   tencent.raw        target_id/uin/is_friend/is_op/is_self/gift_url/rich_id_type/
//                      hot_type/user_vip_degree/data_key/hide_show_like_background/boost/
//                      block_quality_subtype
//   tencent.author     nick/head_url/qq_head_url/vuid
//   tencent.bubble     id/level_pic/head_pic/back_pic/back_color
//   tencent.color      原始 str_color_info_json 串 + highlight_color + colors(hex)
//   tencent.signals    show_weight/up_count/content_score/report_like_score/show_like_type
//   tencent.quality    barrage_quality(hex)
//   tencent.render     track_type/priority/hold_time/content_type/first_tag
//   tencent.action     action_info(hex)
//   tencent.parent     parent_comment(hex)
//   tencent.reply      reply_info(hex)
//   tencent.gift       st_gift_info(hex)
//   tencent.share      share_item(hex)
//   tencent.sku        relate_sku_info（每个元素 hex）
//   tencent.first_info first_info(hex)
//   tencent.affix      dm_affix(hex)
//   tencent.operation  activity_type/dm_type/effect_id/operation_data(hex)
//   tencent.extra_data extra_data map（键 → type_url + value hex）
//   tencent.render     也承载 vec_voice_data/vec_image_data/vec_video_data（每个元素 hex）

///|
/// 把 protobuf 子消息序列化后 hex 编码（失败返回空串，并让调用方记损失）
fn pb_hex_of_msg(write : (&@libpb.Writer) -> Unit raise) -> String raise {
  let buf : @buffer.Buffer = Buffer()
  let w : &@libpb.Writer = buf
  write(w)
  @dan_any.hex_encode(buf.to_bytes())
}

///|
/// 构建 origin 扩展（PB 版）
fn pb_build_extensions(
  c : @tp.DMComment,
  id_captured : Bool,
  author_captured : Bool,
) -> Array[@v3.ExtensionPayload] raise {
  let out : Array[@v3.ExtensionPayload] = []
  // ---- tencent.raw（标量）----
  let raw_pairs : Array[(String, @jsonlib.Json)] = []
  // Int64 一律以**十进制字符串**存进扩展：`jnum64` 走 Double，超 2^53 会丢精度，
  // 导出时写回的就是错值（2026-11-29 代码审查 L4）。
  if c.ddw_target_id != 0L {
    raw_pairs.push(("target_id", jstr(c.ddw_target_id.to_string())))
  }
  // `ddw_uin`(4) 与 `vuid`(40) 是**两个不同字段**：vuid 是字符串发送者 ID，
  // ddw_uin 是 int64。二者都要独立保留——曾经因为"vuid 已作为 Author.id"就跳过
  // uin，导致导出时 uin 从 Author.id 反推出来假值（且可能是 vuid 的数字部分）。
  if c.ddw_uin != 0L {
    raw_pairs.push(("uin", jstr(c.ddw_uin.to_string())))
  }
  let _ = author_captured
  if c.dw_is_friend != 0 {
    raw_pairs.push(("is_friend", jnum(c.dw_is_friend)))
  }
  if c.dw_is_op != 0 {
    raw_pairs.push(("is_op", jnum(c.dw_is_op)))
  }
  if c.dw_is_self != 0 {
    raw_pairs.push(("is_self", jnum(c.dw_is_self)))
  }
  if c.str_gift_url != "" {
    raw_pairs.push(("gift_url", jstr(c.str_gift_url)))
  }
  if c.rich_id_type != 0 {
    raw_pairs.push(("rich_id_type", jnum(c.rich_id_type)))
  }
  if c.hot_type != 0 {
    raw_pairs.push(("hot_type", jnum(c.hot_type)))
  }
  if c.user_vip_degree != 0 {
    raw_pairs.push(("user_vip_degree", jnum(c.user_vip_degree)))
  }
  if c.data_key != "" {
    raw_pairs.push(("data_key", jstr(c.data_key)))
  }
  if c.hide_show_like_background {
    raw_pairs.push(("hide_show_like_background", @jsonlib.Json::boolean(true)))
  }
  if c.boost != 0 {
    raw_pairs.push(("boost", jnum(c.boost)))
  }
  if c.block_quality_subtype.length() > 0 {
    let arr : Array[@jsonlib.Json] = []
    for v in c.block_quality_subtype {
      arr.push(jnum(v))
    }
    raw_pairs.push(("block_quality_subtype", @jsonlib.Json::array(arr)))
  }
  let _ = id_captured
  if raw_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_RAW,
        @json_ext.jobj(raw_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.author ----
  let author_pairs : Array[(String, @jsonlib.Json)] = []
  if c.str_nick_name != "" {
    author_pairs.push(("nick", jstr(c.str_nick_name)))
  }
  if c.str_head_url != "" {
    author_pairs.push(("head_url", jstr(c.str_head_url)))
  }
  if c.str_qqhead_url != "" {
    author_pairs.push(("qq_head_url", jstr(c.str_qqhead_url)))
  }
  if c.vuid != "" {
    author_pairs.push(("vuid", jstr(c.vuid)))
  }
  if author_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_AUTHOR,
        @json_ext.jobj(author_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.bubble ----
  let bubble_pairs : Array[(String, @jsonlib.Json)] = []
  if c.str_bubble_id != "" {
    bubble_pairs.push(("id", jstr(c.str_bubble_id)))
  }
  if c.str_hlw_level_pic != "" {
    bubble_pairs.push(("level_pic", jstr(c.str_hlw_level_pic)))
  }
  if c.str_danmu_back_head_pic != "" {
    bubble_pairs.push(("head_pic", jstr(c.str_danmu_back_head_pic)))
  }
  if c.str_danmu_back_pic != "" {
    bubble_pairs.push(("back_pic", jstr(c.str_danmu_back_pic)))
  }
  if c.str_danmu_back_color != "" {
    bubble_pairs.push(("back_color", jstr(c.str_danmu_back_color)))
  }
  if bubble_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_BUBBLE,
        @json_ext.jobj(bubble_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.color（原始串 + highlight + colors 子树 hex）----
  let color_pairs : Array[(String, @jsonlib.Json)] = []
  if c.str_color_info_json != "" {
    color_pairs.push(("content_style_raw", jstr(c.str_color_info_json)))
    // 解析出 gradient 端点，供导出侧无损回放（也便于下游读取）
    match @sem.parse_gradient_pair(c.str_color_info_json) {
      Some((left, right)) => {
        color_pairs.push(
          (
            "gradient",
            @jsonlib.Json::array([jstr(left), jstr(right)]),
          ),
        )
      }
      None => ()
    }
  }
  if c.highlight_color != "" {
    color_pairs.push(("highlight_color", jstr(c.highlight_color)))
  }
  match c.colors {
    Some(cols) => {
      let hex = pb_hex_of_msg(w => @tp.DanmakuColors::write(cols, w))
      color_pairs.push(("colors", jstr(hex)))
    }
    None => ()
  }
  if color_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_COLOR,
        @json_ext.jobj(color_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.signals（不生成 WeightSignal）----
  let signal_pairs : Array[(String, @jsonlib.Json)] = []
  if c.show_weight != 0 {
    signal_pairs.push(("show_weight", jnum(c.show_weight)))
  }
  if c.dw_up_count != 0 {
    signal_pairs.push(("up_count", jnum(c.dw_up_count)))
  }
  if c.content_score != 0.0F {
    signal_pairs.push(("content_score", @jsonlib.Json::number(c.content_score.to_double())))
  }
  if c.report_like_score != 0.0F {
    signal_pairs.push(
      ("report_like_score", @jsonlib.Json::number(c.report_like_score.to_double())),
    )
  }
  if c.show_like_type != 0 {
    signal_pairs.push(("show_like_type", jnum(c.show_like_type)))
  }
  if signal_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_SIGNALS,
        @json_ext.jobj(signal_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.quality ----
  match c.barrage_quality {
    Some(q) => {
      let hex = pb_hex_of_msg(w => @tp.BarrageQuality::write(q, w))
      out.push(
        ext(
          @sem.TENCENT_PLATFORM,
          @sem.TENCENT_EXT_QUALITY,
          @json_ext.jobj([("hex", jstr(hex))]).stringify(),
        ),
      )
    }
    None => ()
  }
  // ---- tencent.render（含富媒体数组）----
  let render_pairs : Array[(String, @jsonlib.Json)] = []
  let track = c.track_type.to_enum().0.reinterpret_as_int()
  if track != 0 {
    render_pairs.push(("track_type", jnum(track)))
  }
  if c.dw_priority != 0 {
    render_pairs.push(("priority", jnum(c.dw_priority)))
  }
  if c.dw_hold_time != 0 {
    render_pairs.push(("hold_time", jnum(c.dw_hold_time)))
  }
  if c.dw_danmu_content_type != 0 {
    render_pairs.push(("content_type", jnum(c.dw_danmu_content_type)))
  }
  if c.dw_first_tag != 0 {
    render_pairs.push(("first_tag", jnum(c.dw_first_tag)))
  }
  // 富媒体：每个元素一个 hex
  let push_msg_arr : (String, Array[String]) -> Unit = (key, hexes) => {
    if hexes.length() > 0 {
      let arr : Array[@jsonlib.Json] = []
      for h in hexes {
        arr.push(jstr(h))
      }
      render_pairs.push((key, @jsonlib.Json::array(arr)))
    }
  }
  let voice_hexes : Array[String] = []
  for v in c.vec_voice_data {
    voice_hexes.push(pb_hex_of_msg(w => @tp.DMApolloVoiceData::write(v, w)))
  }
  push_msg_arr("voice_data", voice_hexes)
  let image_hexes : Array[String] = []
  for v in c.vec_image_data {
    image_hexes.push(pb_hex_of_msg(w => @tp.DMCircleMsgImageUrl::write(v, w)))
  }
  push_msg_arr("image_data", image_hexes)
  let video_hexes : Array[String] = []
  for v in c.vec_video_data {
    video_hexes.push(pb_hex_of_msg(w => @tp.DMCircleShortVideoUrl::write(v, w)))
  }
  push_msg_arr("video_data", video_hexes)
  if render_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_RENDER,
        @json_ext.jobj(render_pairs).stringify(),
      ),
    )
  }
  // ---- 单个嵌套 message：统一写成 {"hex": "<bytes>"} ----
  match c.action_info {
    Some(v) =>
      out.push(
        ext(
          @sem.TENCENT_PLATFORM,
          @sem.TENCENT_EXT_ACTION,
          @json_ext.jobj([
            ("hex", jstr(pb_hex_of_msg(w => @tp.DMCommentActionInfo::write(v, w)))),
          ]).stringify(),
        ),
      )
    None => ()
  }
  match c.parent_comment {
    Some(v) =>
      out.push(
        ext(
          @sem.TENCENT_PLATFORM,
          @sem.TENCENT_EXT_PARENT,
          @json_ext.jobj([
            (
              "hex",
              jstr(pb_hex_of_msg(w => @tp.DMParentCommentInfo::write(v, w))),
            ),
          ]).stringify(),
        ),
      )
    None => ()
  }
  match c.reply_info {
    Some(v) =>
      out.push(
        ext(
          @sem.TENCENT_PLATFORM,
          @sem.TENCENT_EXT_REPLY,
          @json_ext.jobj([
            ("hex", jstr(pb_hex_of_msg(w => @tp.DMCommentReply::write(v, w)))),
          ]).stringify(),
        ),
      )
    None => ()
  }
  match c.st_gift_info {
    Some(v) =>
      out.push(
        ext(
          @sem.TENCENT_PLATFORM,
          @sem.TENCENT_EXT_GIFT,
          @json_ext.jobj([
            ("hex", jstr(pb_hex_of_msg(w => @tp.DMGiftInfo::write(v, w)))),
          ]).stringify(),
        ),
      )
    None => ()
  }
  match c.share_item {
    Some(v) =>
      out.push(
        ext(
          @sem.TENCENT_PLATFORM,
          @sem.TENCENT_EXT_SHARE,
          @json_ext.jobj([
            ("hex", jstr(pb_hex_of_msg(w => @tp.ShareItem::write(v, w)))),
          ]).stringify(),
        ),
      )
    None => ()
  }
  match c.first_info {
    Some(v) =>
      out.push(
        ext(
          @sem.TENCENT_PLATFORM,
          @sem.TENCENT_EXT_FIRST_INFO,
          @json_ext.jobj([
            ("hex", jstr(pb_hex_of_msg(w => @tp.DMFirstInfo::write(v, w)))),
          ]).stringify(),
        ),
      )
    None => ()
  }
  match c.dm_affix {
    Some(v) =>
      out.push(
        ext(
          @sem.TENCENT_PLATFORM,
          @sem.TENCENT_EXT_AFFIX,
          @json_ext.jobj([
            ("hex", jstr(pb_hex_of_msg(w => @tp.DMCommentAffix::write(v, w)))),
          ]).stringify(),
        ),
      )
    None => ()
  }
  // ---- tencent.sku（每个元素 hex）----
  if c.relate_sku_info.length() > 0 {
    let arr : Array[@jsonlib.Json] = []
    for v in c.relate_sku_info {
      arr.push(jstr(pb_hex_of_msg(w => @tp.SkuItem::write(v, w))))
    }
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_SKU,
        @json_ext.jobj([("items", @jsonlib.Json::array(arr))]).stringify(),
      ),
    )
  }
  // ---- tencent.operation ----
  let op_pairs : Array[(String, @jsonlib.Json)] = []
  if c.operation_dm_activity_type != 0 {
    op_pairs.push(("activity_type", jnum(c.operation_dm_activity_type)))
  }
  if c.operation_dm_type != 0 {
    op_pairs.push(("dm_type", jnum(c.operation_dm_type)))
  }
  if c.effect_id != "" {
    op_pairs.push(("effect_id", jstr(c.effect_id)))
  }
  match c.operation_data {
    Some(v) =>
      op_pairs.push(("data_hex", jstr(pb_hex_of_msg(w => @tp.Any::write(v, w)))))
    None => ()
  }
  if op_pairs.length() > 0 {
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_OPERATION,
        @json_ext.jobj(op_pairs).stringify(),
      ),
    )
  }
  // ---- tencent.extra_data（map<int32, Any>）----
  if c.extra_data.length() > 0 {
    let entries : Array[@jsonlib.Json] = []
    for k in c.extra_data.keys() {
      match c.extra_data.get(k) {
        Some(v) =>
          entries.push(
            @json_ext.jobj([
              ("key", jnum(k)),
              ("type_url", jstr(v.type_url)),
              ("value_hex", jstr(@dan_any.hex_encode(v.value))),
            ]),
          )
        None => ()
      }
    }
    out.push(
      ext(
        @sem.TENCENT_PLATFORM,
        @sem.TENCENT_EXT_EXTRA_DATA,
        @json_ext.jobj([("entries", @jsonlib.Json::array(entries))]).stringify(),
      ),
    )
  }
  out
}
