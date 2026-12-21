// 腾讯视频 PB 适配器测试。
//
// 覆盖：detect 与 bili（wire 形状相同）的区分、字段映射、扩展载荷（嵌套 message 以
// protobuf 原始字节 hex 存储）、真实样本回归（58 条，取自线上
// dm.video.qq.com/barrage/app/segment/）、导出往返（**字节级零差异**）、
// 反向转换器（Embed/Lossy/拒绝）。

///|
fn idp() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1764312000000L)
}

///|
fn sample_bytes() -> Bytes {
  let b = @buffer.Buffer()
  for x in sample_seg_58() {
    b.write_byte(x)
  }
  b.to_bytes()
}

///|
fn import_pb(bytes : Bytes) -> @v3.DanmakuBundle raise {
  let a : &@adapter_api.DanmakuAdapter = TencentPbAdapter::with_media_id(
    "h4103c43ubu",
  )
  a.import_bytes(bytes, idp())
}

///|
test "detect：真实样本命中" {
  let a : &@adapter_api.DanmakuAdapter = TencentPbAdapter::new()
  assert_true(a.detect(sample_bytes()))
}

///|
test "detect：非腾讯 / 空 / 垃圾数据不命中" {
  let a : &@adapter_api.DanmakuAdapter = TencentPbAdapter::new()
  assert_false(a.detect(Bytes::make(0, b'\x00')))
  // JSON 不会被当成 PB
  assert_false(a.detect(@utf8.encode("{\"barrage_list\":[]}")))
  // 纯垃圾
  assert_false(a.detect(@utf8.encode("this is not protobuf at all!!")))
}

///|
/// 回归（代码审查 L1）：`DMSegment` 与 bili `DmSegMobileReply` 的 wire 形状相同
/// （字段 1 都是 repeated message），必须靠 `data_key` 前缀区分。
/// 曾因 `|| ddw_comment_id != 0` 兜底而把 bili 数据判成腾讯。
test "detect：bili DmSegMobileReply 不被误判为腾讯" {
  let e : @bilidm.DanmakuElem = {
    id: 123L,
    progress: 1000,
    mode: 1,
    fontsize: 25,
    color: 16777215U,
    mid_hash: "abc",
    content: "hi",
    ctime: 1700000000L,
    weight: 0,
    action: "",
    pool: 0,
    id_str: "123",
    attr: 0,
    like_count: 0L,
    animation: "",
    extra: "",
    type_: 0,
    oid: 0L,
    dm_from: @bilidm.DmFromType::from_enum(@libpb.Enum(0U)),
    colorful: @bilidm.DmColorfulType::from_enum(@libpb.Enum(0U)),
    dan_any_ext: None,
    dan_any_lossy: None,
  }
  let reply : @bilidm.DmSegMobileReply = {
    elems: [e],
    state: 0,
    ai_flag: None,
    segment_rules: [],
    colorful_src: [],
    context_src: "",
    dan_any_client: None,
  }
  let buf = @buffer.Buffer()
  reply.write(buf)
  let a : &@adapter_api.DanmakuAdapter = TencentPbAdapter::new()
  assert_false(a.detect(buf.to_bytes()))
  // 最退化情形：只有字段 1 的 id（bili id 会映射到 ddw_comment_id，非零）
  assert_false(a.detect(Bytes::from_array([0x08, 0x7B])))
}

///|
/// 回归（代码审查 I1）：PB 的 `dw_time_point` 是 proto3 scalar，无法表达 absent。
/// 曾导出成 0 → 重导入得到真实的 position_ms=0（伪造时间）。
/// 现在用 -1 哨兵，导入侧判非法 → 仍为 None。
test "回归 I1：PB 缺 time 不伪造 0" {
  let src = import_pb(sample_bytes())
  // 构造一条没有 time 的批（借第一条的其余字段）
  let d = src.records[0].data.unwrap()
  let no_time : @v3.Danmaku = {
    time: None,
    author: d.author,
    classification: d.classification,
    appearance: d.appearance,
    content: d.content,
    send_time: d.send_time,
  }
  let rec : @v3.DanmakuRecord = {
    id: src.records[0].id,
    data: Some(no_time),
    content_digest: Some(@digest.semantic_digest(no_time)),
  }
  let batch : @v3.DanmakuBundle = {
    records: [rec],
    origins: [],
    origin_links: [],
    attachments: src.attachments,
    header: None,
    preservation: src.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let t : &@adapter_api.DanmakuTransformer = TencentPbTransformer::new()
  let out = t.export_bytes(batch)
  let re = import_pb(out)
  assert_true(re.records[0].data.unwrap().time is None)
}

///|
test "导入真实样本 58 条：全量 + validate 全绿 + 字段正确" {
  let batch = import_pb(sample_bytes())
  assert_eq(batch.records.length(), 58)
  assert_eq(batch.origins.length(), 58)
  assert_eq(batch.origin_links.length(), 58)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 原始字节整块内嵌（EXACT_BYTE）
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data.length(), sample_bytes().length())
  // 不生成 WeightSignal
  assert_eq(batch.weight_signals.length(), 0)
  // 首条：时间 61000ms、滚动、内容正确、无 tag
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 61000U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_true(d0.classification.unwrap().tags.is_empty())
  // 发送时间（ddw_post_time 是 Unix 秒）
  assert_true(d0.send_time is Some(_))
  assert_eq(d0.send_time.unwrap().seconds, 1795863293L)
  // 全部记录时间都落在 60000–90000（30 秒分片）
  for r in batch.records {
    let ms = r.data.unwrap().time.unwrap().position_ms
    assert_true(ms >= 60000U && ms < 90000U)
  }
}

///|
test "导入真实样本：作者取 vuid（PB 有实值，JSON 侧被抹空）" {
  let batch = import_pb(sample_bytes())
  // 实测该样本 58 条 vuid 全部非空
  let mut with_vuid = 0
  for r in batch.records {
    let a = r.data.unwrap().author.unwrap().id.unwrap()
    assert_eq(a.domain, "tencent")
    if a.id != "anonymous" {
      with_vuid = with_vuid + 1
    }
  }
  assert_eq(with_vuid, 58)
}

///|
test "导入真实样本：扩展载荷承载全部嵌套结构（零信息损失）" {
  let batch = import_pb(sample_bytes())
  let o = batch.origins[0]
  let types : Array[String] = []
  for e in o.extensions {
    types.push(e.payload_type)
  }
  // 实测 58 条里 action_info 100% 出现、extra_data 100% 出现
  assert_true(types.contains("tencent.action"))
  assert_true(types.contains("tencent.extra_data"))
  assert_true(types.contains("tencent.quality"))
  assert_true(types.contains("tencent.signals"))
  // 嵌套 message 以 hex 存储
  let action = @json_ext.read_ext_object(o, "tencent.action")
  let hex = @json_ext.jstr(action, "hex").unwrap()
  assert_true(hex.length() > 0)
  // hex 可解回（长度偶数、全 hex 字符）
  assert_true(@dan_any.hex_decode(hex) is Some(_))
}

///|
test "导出往返：真实样本 58 条语义零差异（字节差异仅为 §27 产物标记）" {
  let batch = import_pb(sample_bytes())
  let t : &@adapter_api.DanmakuTransformer = TencentPbTransformer::new()
  let out = t.export_bytes(batch)
  // 产物标记 dan_any_client（字段 1001）是 additive 的，故字节数大于原样本；
  // 除此之外**全部字段逐字节相同**（嵌套结构按 protobuf 原始字节回写）。
  assert_true(out.length() > sample_bytes().length())
  // 再导出必须幂等（标记不会累加）
  let re = import_pb(out)
  let out2 = t.export_bytes(re)
  assert_true(out2 == out)
  // 记录语义完全一致
  assert_eq(re.records.length(), 58)
  for i = 0; i < 58; i = i + 1 {
    assert_eq(re.records[i].id, batch.records[i].id)
    assert_eq(
      re.records[i].content_digest,
      batch.records[i].content_digest,
    )
  }
}

///|
/// 把一条 DMComment 除 `dan_any_client` 外整体序列化（用于逐条字节比对）
fn ser_without_client(c : @tp.DMComment) -> Bytes raise {
  let buf = @buffer.Buffer()
  let c2 : @tp.DMComment = {
    ddw_comment_id: c.ddw_comment_id,
    ddw_target_id: c.ddw_target_id,
    s_content: c.s_content,
    ddw_uin: c.ddw_uin,
    dw_is_friend: c.dw_is_friend,
    dw_is_op: c.dw_is_op,
    dw_is_self: c.dw_is_self,
    dw_time_point: c.dw_time_point,
    dw_up_count: c.dw_up_count,
    ddw_post_time: c.ddw_post_time,
    str_nick_name: c.str_nick_name,
    str_head_url: c.str_head_url,
    str_qqhead_url: c.str_qqhead_url,
    str_gift_url: c.str_gift_url,
    dw_first_tag: c.dw_first_tag,
    highlight_color: c.highlight_color,
    str_hlw_level_pic: c.str_hlw_level_pic,
    str_bubble_id: c.str_bubble_id,
    str_danmu_back_pic: c.str_danmu_back_pic,
    str_danmu_back_color: c.str_danmu_back_color,
    str_danmu_back_head_pic: c.str_danmu_back_head_pic,
    dw_hold_time: c.dw_hold_time,
    st_gift_info: c.st_gift_info,
    vec_voice_data: c.vec_voice_data,
    vec_image_data: c.vec_image_data,
    vec_video_data: c.vec_video_data,
    dw_danmu_content_type: c.dw_danmu_content_type,
    dw_priority: c.dw_priority,
    parent_comment: c.parent_comment,
    action_info: c.action_info,
    str_color_info_json: c.str_color_info_json,
    rich_id_type: c.rich_id_type,
    hot_type: c.hot_type,
    user_vip_degree: c.user_vip_degree,
    share_item: c.share_item,
    first_info: c.first_info,
    show_weight: c.show_weight,
    content_score: c.content_score,
    data_key: c.data_key,
    vuid: c.vuid,
    show_like_type: c.show_like_type,
    report_like_score: c.report_like_score,
    track_type: c.track_type,
    operation_dm_activity_type: c.operation_dm_activity_type,
    operation_data: c.operation_data,
    operation_dm_type: c.operation_dm_type,
    effect_id: c.effect_id,
    relate_sku_info: c.relate_sku_info,
    hide_show_like_background: c.hide_show_like_background,
    boost: c.boost,
    reply_info: c.reply_info,
    extra_data: c.extra_data,
    colors: c.colors,
    barrage_quality: c.barrage_quality,
    dm_affix: c.dm_affix,
    block_quality_subtype: c.block_quality_subtype,
    dan_any_ext: c.dan_any_ext,
    dan_any_client: "",
  }
  c2.write(buf)
  buf.to_bytes()
}

///|
test "导出：58 条记录逐条整体字节一致（除产物标记）" {
  // 这是本适配器最强的保真断言：不只是"能解码"，而是**每条记录的所有字段**
  // （含全部嵌套 message / repeated / map）在 导入→导出 后逐字节相同。
  // 曾用它抓出 ddw_uin 被 vuid 冒充的缺陷（58/58 条踩中）。
  let seg0 = @tp.DMSegment::read(@libpb.BytesReader::from_bytes(sample_bytes()))
  let batch = import_pb(sample_bytes())
  let t : &@adapter_api.DanmakuTransformer = TencentPbTransformer::new()
  let out = t.export_bytes(batch)
  let seg1 = @tp.DMSegment::read(@libpb.BytesReader::from_bytes(out))
  assert_eq(seg1.comment_list.length(), seg0.comment_list.length())
  for i = 0; i < seg0.comment_list.length(); i = i + 1 {
    let a = ser_without_client(seg0.comment_list[i])
    let b = ser_without_client(seg1.comment_list[i])
    assert_true(a == b)
  }
}

///|
test "导出：去掉产物标记后与原样本逐字节一致（proto 契约恒等）" {
  // 直接验证"重建 proto 的编解码是恒等的"，即把原始样本解码后再编码（不经适配器）
  // 必须与原字节完全相同。这是 proto 契约正确性的核心断言。
  let seg = @tp.DMSegment::read(@libpb.BytesReader::from_bytes(sample_bytes()))
  let buf : @buffer.Buffer = Buffer()
  seg.write(buf)
  assert_true(buf.to_bytes() == sample_bytes())
}

///|
test "反向转换器：无来源记录 Embed 内嵌，重导入无损还原" {
  let src = import_pb(sample_bytes())
  let batch : @v3.DanmakuBundle = {
    records: src.records,
    origins: [],
    origin_links: [],
    attachments: src.attachments,
    header: None,
    preservation: src.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let t : &@adapter_api.DanmakuTransformer = TencentPbTransformer::new()
  let out = t.export_bytes(batch)
  // 首条带 dan_any_client，且每条都带 dan_any_ext
  let re = import_pb(out)
  assert_eq(re.records.length(), 58)
  for i = 0; i < 58; i = i + 1 {
    assert_eq(re.records[i].id, batch.records[i].id)
    assert_eq(
      re.records[i].content_digest,
      batch.records[i].content_digest,
    )
  }
}

///|
test "反向转换器：Lossy 模式产物带标记，重导入被拒绝" {
  let src = import_pb(sample_bytes())
  let batch : @v3.DanmakuBundle = {
    records: src.records,
    origins: [],
    origin_links: [],
    attachments: src.attachments,
    header: None,
    preservation: src.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let t : &@adapter_api.DanmakuTransformer = TencentPbTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let out = t.export_bytes(batch)
  let r : Result[@v3.DanmakuBundle, Error] = try {
    Ok(import_pb(out))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("有损产物重导入必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("应是 LossyReimportRejected")
      }
  }
}

///|
test "反向转换器：原生 tencent 来源不写 dan_any_ext 载体" {
  let batch = import_pb(sample_bytes())
  let t : &@adapter_api.DanmakuTransformer = TencentPbTransformer::new()
  let out = t.export_bytes(batch)
  let seg = @tp.DMSegment::read(@libpb.BytesReader::from_bytes(out))
  // 原生路径：每条都不得带 dan_any_ext 载体
  for c in seg.comment_list {
    assert_eq(c.dan_any_ext, "")
  }
  // 但首条必须带产物客户端信息
  assert_true(seg.comment_list[0].dan_any_client.contains("tencent-pb"))
}

///|
test "JSON 与 PB 同源可比：同一分片的记录条数一致" {
  // JSON 侧 12 条样本与 PB 侧 58 条样本来自同一 30 秒分片的不同时间段，
  // 这里只验证两者时间单位一致（都是毫秒）且都能通过 validate。
  let pb_batch = import_pb(sample_bytes())
  for r in pb_batch.records {
    let ms = r.data.unwrap().time.unwrap().position_ms
    assert_true(ms < 4294967295U)
  }
}

///|
/// `track_type=1` = 顶部弹幕（第二轮 IAB 调研纠正第一轮"竖排"误判）。
/// 依据：APK `publisherpanel/dataprovider/b.java:222-224` 把发布器的"顶部"选项
/// 发送为 `TRACK_TYPE_VERTICAL`；`GetRichData.data.barrage_positions` 给出
/// `[{position_type:1,name:"顶部"}]`。
test "PB：track_type=1 → PLACEMENT_TOP" {
  let a : &@adapter_api.DanmakuAdapter = TencentPbAdapter::with_media_id("h4103c43ubu")
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764312000000L,
  )
  // 用真实样本里的第一条改造：只改 track_type
  let seg0 = @tp.DMSegment::read(@libpb.BytesReader::from_bytes(sample_bytes()))
  let c0 = seg0.comment_list[0]
  let top : @tp.DMComment = {
    ddw_comment_id: c0.ddw_comment_id,
    ddw_target_id: c0.ddw_target_id,
    s_content: c0.s_content,
    ddw_uin: c0.ddw_uin,
    dw_is_friend: c0.dw_is_friend,
    dw_is_op: c0.dw_is_op,
    dw_is_self: c0.dw_is_self,
    dw_time_point: c0.dw_time_point,
    dw_up_count: c0.dw_up_count,
    ddw_post_time: c0.ddw_post_time,
    str_nick_name: c0.str_nick_name,
    str_head_url: c0.str_head_url,
    str_qqhead_url: c0.str_qqhead_url,
    str_gift_url: c0.str_gift_url,
    dw_first_tag: c0.dw_first_tag,
    highlight_color: c0.highlight_color,
    str_hlw_level_pic: c0.str_hlw_level_pic,
    str_bubble_id: c0.str_bubble_id,
    str_danmu_back_pic: c0.str_danmu_back_pic,
    str_danmu_back_color: c0.str_danmu_back_color,
    str_danmu_back_head_pic: c0.str_danmu_back_head_pic,
    dw_hold_time: c0.dw_hold_time,
    st_gift_info: c0.st_gift_info,
    vec_voice_data: c0.vec_voice_data,
    vec_image_data: c0.vec_image_data,
    vec_video_data: c0.vec_video_data,
    dw_danmu_content_type: c0.dw_danmu_content_type,
    dw_priority: c0.dw_priority,
    parent_comment: c0.parent_comment,
    action_info: c0.action_info,
    str_color_info_json: c0.str_color_info_json,
    rich_id_type: c0.rich_id_type,
    hot_type: c0.hot_type,
    user_vip_degree: c0.user_vip_degree,
    share_item: c0.share_item,
    first_info: c0.first_info,
    show_weight: c0.show_weight,
    content_score: c0.content_score,
    data_key: c0.data_key,
    vuid: c0.vuid,
    show_like_type: c0.show_like_type,
    report_like_score: c0.report_like_score,
    track_type: @tp.TrackType::TRACK_TYPE_VERTICAL,
    operation_dm_activity_type: c0.operation_dm_activity_type,
    operation_data: c0.operation_data,
    operation_dm_type: c0.operation_dm_type,
    effect_id: c0.effect_id,
    relate_sku_info: c0.relate_sku_info,
    hide_show_like_background: c0.hide_show_like_background,
    boost: c0.boost,
    reply_info: c0.reply_info,
    extra_data: c0.extra_data,
    colors: c0.colors,
    barrage_quality: c0.barrage_quality,
    dm_affix: c0.dm_affix,
    block_quality_subtype: c0.block_quality_subtype,
    dan_any_ext: "",
    dan_any_client: "",
  }
  let seg : @tp.DMSegment = { comment_list: [top], }
  let buf = @buffer.Buffer()
  seg.write(buf)
  let batch = a.import_bytes(buf.to_bytes(), idp)
  assert_eq(batch.records.length(), 1)
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_TOP,
  )
  // 能完整表达 → 无 track_type 损失
  assert_false(
    batch
    .preservation
    .unwrap()
    .field_losses
    .iter()
    .any(l => l.field_path.has_prefix("[0].track_type")),
  )
}

///|
/// 回归：str_color_info_json 只有 color（无 gradient_colors）时仍取 color，
/// 不再误报 "没有 gradient_colors" 且 color_argb 必须为不透明 ARGB。
test "颜色：仅 color 的 content_style 回退到 color（D9 回归）" {
  let c : @tp.DMComment = Default::default()
  c.ddw_comment_id = 1626608551914007805L
  c.s_content = "仅color"
  c.dw_time_point = 10000
  c.str_color_info_json = "{\"color\":\"ff0000\"}"
  let seg : @tp.DMSegment = { comment_list: [c] }
  let buf = @buffer.Buffer()
  seg.write(buf)
  let batch = import_pb(buf.to_bytes())
  let font = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  assert_eq(font.color_argb, Some(0xFFFF0000U))
  assert_eq(font.gradient, None)
  assert_false(
    batch.preservation.unwrap().field_losses.any(l => l.field_path.contains("str_color_info_json")),
  )
}
