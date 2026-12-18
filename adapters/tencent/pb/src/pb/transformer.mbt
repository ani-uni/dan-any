// 腾讯视频（Tencent Video / qqlive）弹幕 protobuf 导出 Transformer。
//
// v2 无 tencent 导出（`git show main:src/adapters/tencent.ts` 只有 Adapter + Metadata）。
// 输出契约：proto/compat/tencent/videodanmaku/v1/videodanmaku.proto
// （从官方 APK 生成代码重建；真实样本解码→编码逐字节一致已验证）
//
// 输出结构：
//   DMSegment{ comment_list: [DMComment] }   （30 秒分片，与 `/barrage/app/segment/` 同构）
//
// 规则：
// - 标量字段：先按 `tencent.*` 扩展原样回放，再用标准语义覆盖
//   s_content(3) / dw_time_point(8) / ddw_comment_id(1) / ddw_post_time(10) /
//   track_type(43) / str_color_info_json(31) —— 编辑器改过的以标准语义为准。
// - 嵌套 message 与 repeated/map：从 `tencent.*` 的 hex 解开后**原样写回**
//   （零信息损失；导入侧就是按这个形态存的）。
// - `dan_any_ext`(1000) / `dan_any_client`(1001)：反向转换器载体，见下。
//
// 反向转换器（§22/§23/§27）：
// - 带 tencent 来源（platform="tencent" && format="tencent.pb"）且非"载体内嵌还原"
//   → 直接还原，不写载体；升级产物 + 运行时有损 → 强制 dan_any_ext="lossy"
// - 无来源记录 → Embed（hex(DanmakuRecord)）/ Lossy（"lossy"）
// - 产物客户端信息写 dan_any_client(1001)，只写首条

///|
pub const TENCENT_PB_TRANSFORMER_ID : String = "dan_any.transformer.tencent-pb"

///|
#derive(Eq, Debug)
pub struct TencentPbTransformer {
  /// 无 tencent 来源记录的语义转换模式
  embed : @sem.TencentEmbedMode
}

///|
pub fn TencentPbTransformer::new() -> Self {
  { embed: @sem.TencentEmbedMode::Embed, }
}

///|
pub fn TencentPbTransformer::with_options(embed : @sem.TencentEmbedMode) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for TencentPbTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: TENCENT_PB_TRANSFORMER_ID,
    version: TENCENT_PB_ADAPTER_VERSION,
    platform: "tencent", carrier: "pb", format_version: None, source: None,
  }
}

///|
fn ext_obj(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
fn ext_str(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
fn ext_int(m : Map[String, @jsonlib.Json], key : String) -> Int? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
    Some(@jsonlib.Json::String(s)) =>
      match @sem.parse_int64_str(s) {
        Some(v) => Some(v.to_int())
        None => None
      }
    _ => None
  }
}

///|
fn ext_int64(m : Map[String, @jsonlib.Json], key : String) -> Int64? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= -9.2233720368547758e18 && n <= 9.2233720368547758e18 {
        Some(n.to_int64())
      } else {
        None
      }
    Some(@jsonlib.Json::String(s)) => @sem.parse_int64_str(s)
    _ => None
  }
}

///|
fn ext_float(m : Map[String, @jsonlib.Json], key : String) -> Float? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => {
      let f : Float? = Some(Float::from_double(n))
      f
    }
    _ => None
  }
}

///|
fn ext_bool(m : Map[String, @jsonlib.Json], key : String) -> Bool? {
  match m.get(key) {
    Some(@jsonlib.Json::True) => Some(true)
    Some(@jsonlib.Json::False) => Some(false)
    _ => None
  }
}

///|
/// hex → Bytes（失败返回 None）
fn hex_to_bytes(hex : String) -> Bytes? {
  @dan_any.hex_decode(hex)
}

///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct TencentPbExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn TencentPbExportSession::new(t : TencentPbTransformer, batch : @v3.DanmakuBundle) -> TencentPbExportSession raise {
  TencentPbExportSession::new_with_state(t, batch)
}

///|
pub fn TencentPbExportSession::new_with_state(t : TencentPbTransformer, batch : @v3.DanmakuBundle) -> TencentPbExportSession raise {

  let origin_by_record : Map[String, @v3.OriginRecord] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      for o in batch.origins {
        if o.id == att.origin_id && o.platform == @sem.TENCENT_PLATFORM {
          if !origin_by_record.contains(link.record_id) {
            origin_by_record[link.record_id] = o
          }
        }
      }
    }
  }
  let mut media_id = ""
  let comments : Array[@tp.DMComment] = []
  let mut first = true
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  // ---- 产物客户端信息（只写首条）----
  if comments.length() > 0 && t.embed != @sem.TencentEmbedMode::Pure {
    let info = @sem.client_info(
      TENCENT_PB_TRANSFORMER_ID,
      TENCENT_PB_ADAPTER_VERSION,
      media_id,
    )
    let info_fields : Array[(String, @jsonlib.Json)] = []
    for pair in info.fields() {
      info_fields.push((pair.0, jstr(pair.1)))
    }
    comments[0].dan_any_client = @json_ext.jobj(info_fields).stringify()
  }
  let seg : @tp.DMSegment = { comment_list: comments, }
  let buf : @buffer.Buffer = Buffer()
  seg.write(buf)
  buf.to_bytes()
  }
  let step_fn = fn(budget : Int) -> @adapter_api.ExportStep raise {
    let limit = if budget <= 0 {
      total
    } else if cursor + budget > total {
      total
    } else {
      cursor + budget
    }
    while cursor < limit {
      let r = batch.records[cursor]
      cursor = cursor + 1

    @progress.report_advance()
    let d = match r.data {
      Some(d) => d
      None => continue
    }
    let origin : @v3.OriginRecord? = origin_by_record.get(r.id)
    match origin {
      Some(o) =>
        match o.source_media {
          Some(m) =>
            if media_id == "" && m.media_id != "" {
              media_id = m.media_id
            }
          None => ()
        }
      None => ()
    }
    let raw = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_RAW)
      None => Map([])
    }
    let author = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_AUTHOR)
      None => Map([])
    }
    let bubble = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_BUBBLE)
      None => Map([])
    }
    let color_ext = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_COLOR)
      None => Map([])
    }
    let signals = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_SIGNALS)
      None => Map([])
    }
    let render = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_RENDER)
      None => Map([])
    }
    let quality = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_QUALITY)
      None => Map([])
    }
    let operation = match origin {
      Some(o) => ext_obj(o, @sem.TENCENT_EXT_OPERATION)
      None => Map([])
    }
    // ---- 内容 ----
    let content = match d.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Text(text) => text
          @v3.DanmakuContent_Body::Native(data) => @utf8.decode(data.clamped_view())
          @v3.DanmakuContent_Body::RichText(_) => ""
          @v3.DanmakuContent_Body::NotSet => ""
        }
      None => ""
    }
    // ---- id ----
    let id : Int64 = match origin {
      Some(o) =>
        match o.source_danmaku {
          Some(sd) =>
            match @sem.parse_int64_str(sd.id) {
              Some(v) => v
              None =>
                match @sem.parse_int64_str(r.id) {
                  Some(v) => v
                  None => 0L
                }
            }
          None =>
            match @sem.parse_int64_str(r.id) {
              Some(v) => v
              None => 0L
            }
        }
      None =>
        match @sem.parse_int64_str(r.id) {
          Some(v) => v
          None => 0L
        }
    }
    // ---- 时间 ----
    // 时间缺失：proto3 scalar 无法表达 absent，故用 **-1 哨兵**写进 dw_time_point，
    // 并在导入侧把负数判为非法 → 置空 + FieldLoss（不伪造 0）。
    // 直接写 0 会让重导入得到真实的 position_ms=0（2026-11-29 代码审查 I1）。
    // position_ms 是 UInt32（上限 4294967295，约 49.7 天），而 DMComment.dw_time_point
    // 是 int32 —— 超 2^31-1 ms（约 24.8 天）必须显式报错，不能经 Int 截断成负数
    // （负数会被导入侧判为非法，等于静默丢时间）。
    let time_point = match d.time {
      Some(t) =>
        if t.position_ms > 2147483647U {
          raise @adapter_api.AdapterError::UnsupportedFeature(
            "position_ms=\{t.position_ms} 超出 int32 范围（dw_time_point 是 int32）",
          )
        } else {
          t.position_ms.reinterpret_as_int()
        }
      None => -1
    }
    let post_time : Int64 = match d.send_time {
      Some(ts) => ts.seconds
      None =>
        // 保留原始值（若扩展里有）以维持往返
        match ext_int64(raw, "post_time") {
          Some(v) => v
          None => 0L
        }
    }
    // ---- track_type：扩展优先（竖排无法从 Placement 恢复）----
    let track_val = match ext_int(render, "track_type") {
      Some(v) => v
      None => @sem.placement_to_track(match d.appearance {
        Some(a) => a.placement
        None => @v3.PLACEMENT_UNSPECIFIED
      })
    }
    // ---- str_color_info_json：原始串优先，否则由 color_argb 合成 ----
    let color_json : String = match ext_str(color_ext, "content_style_raw") {
      Some(s) => s
      None => {
        let cur : UInt32? = match d.appearance {
          Some(a) =>
            match a.font {
              Some(f) => f.color_argb
              None => None
            }
          None => None
        }
        match cur {
          Some(c) => {
            let h = @sem.color_to_hex(c)
            @json_ext.jobj([
              (
                "gradient_colors",
                @jsonlib.Json::array([jstr(h), jstr(h)]),
              ),
              ("color", jstr("ffffff")),
              ("position", @jsonlib.Json::number(1.0)),
            ]).stringify()
          }
          None => ""
        }
      }
    }
    // ---- 嵌套 message：从 hex 解开后原样写回 ----
    let action_info : @tp.DMCommentActionInfo? = match origin {
      Some(o) => {
        let m = ext_obj(o, @sem.TENCENT_EXT_ACTION)
        decode_hex(m, "hex", h => @tp.DMCommentActionInfo::read(
          @libpb.BytesReader::from_bytes(h),
        ))
      }
      None => None
    }
    let parent_comment : @tp.DMParentCommentInfo? = match origin {
      Some(o) => {
        let m = ext_obj(o, @sem.TENCENT_EXT_PARENT)
        decode_hex(m, "hex", h => @tp.DMParentCommentInfo::read(
          @libpb.BytesReader::from_bytes(h),
        ))
      }
      None => None
    }
    let reply_info : @tp.DMCommentReply? = match origin {
      Some(o) => {
        let m = ext_obj(o, @sem.TENCENT_EXT_REPLY)
        decode_hex(m, "hex", h => @tp.DMCommentReply::read(
          @libpb.BytesReader::from_bytes(h),
        ))
      }
      None => None
    }
    let gift_info : @tp.DMGiftInfo? = match origin {
      Some(o) => {
        let m = ext_obj(o, @sem.TENCENT_EXT_GIFT)
        decode_hex(m, "hex", h => @tp.DMGiftInfo::read(
          @libpb.BytesReader::from_bytes(h),
        ))
      }
      None => None
    }
    let share_item : @tp.ShareItem? = match origin {
      Some(o) => {
        let m = ext_obj(o, @sem.TENCENT_EXT_SHARE)
        decode_hex(m, "hex", h => @tp.ShareItem::read(
          @libpb.BytesReader::from_bytes(h),
        ))
      }
      None => None
    }
    let first_info : @tp.DMFirstInfo? = match origin {
      Some(o) => {
        let m = ext_obj(o, @sem.TENCENT_EXT_FIRST_INFO)
        decode_hex(m, "hex", h => @tp.DMFirstInfo::read(
          @libpb.BytesReader::from_bytes(h),
        ))
      }
      None => None
    }
    let dm_affix : @tp.DMCommentAffix? = match origin {
      Some(o) => {
        let m = ext_obj(o, @sem.TENCENT_EXT_AFFIX)
        decode_hex(m, "hex", h => @tp.DMCommentAffix::read(
          @libpb.BytesReader::from_bytes(h),
        ))
      }
      None => None
    }
    let colors : @tp.DanmakuColors? = match ext_str(color_ext, "colors") {
      Some(h) => decode_hex_string(h, h2 => @tp.DanmakuColors::read(
        @libpb.BytesReader::from_bytes(h2),
      ))
      None => None
    }
    let barrage_quality : @tp.BarrageQuality? = match ext_str(quality, "hex") {
      Some(h) => decode_hex_string(h, h2 => @tp.BarrageQuality::read(
        @libpb.BytesReader::from_bytes(h2),
      ))
      None => None
    }
    let operation_data : @tp.Any? = match ext_str(operation, "data_hex") {
      Some(h) => decode_hex_string(h, h2 => @tp.Any::read(
        @libpb.BytesReader::from_bytes(h2),
      ))
      None => None
    }
    // ---- repeated 嵌套：每个元素 hex ----
    let voice_data : Array[@tp.DMApolloVoiceData] = match ext_raw_arr(render, "voice_data") {
      Some(arr) => {
        let out : Array[@tp.DMApolloVoiceData] = []
        for item in arr {
          match item {
            @jsonlib.Json::String(h) =>
              match decode_hex_string(h, h2 => @tp.DMApolloVoiceData::read(
                @libpb.BytesReader::from_bytes(h2),
              )) {
                Some(v) => out.push(v)
                None => ()
              }
            _ => ()
          }
        }
        out
      }
      None => []
    }
    let image_data : Array[@tp.DMCircleMsgImageUrl] = match ext_raw_arr(
      render,
      "image_data",
    ) {
      Some(arr) => {
        let out : Array[@tp.DMCircleMsgImageUrl] = []
        for item in arr {
          match item {
            @jsonlib.Json::String(h) =>
              match decode_hex_string(h, h2 => @tp.DMCircleMsgImageUrl::read(
                @libpb.BytesReader::from_bytes(h2),
              )) {
                Some(v) => out.push(v)
                None => ()
              }
            _ => ()
          }
        }
        out
      }
      None => []
    }
    let video_data : Array[@tp.DMCircleShortVideoUrl] = match ext_raw_arr(
      render,
      "video_data",
    ) {
      Some(arr) => {
        let out : Array[@tp.DMCircleShortVideoUrl] = []
        for item in arr {
          match item {
            @jsonlib.Json::String(h) =>
              match decode_hex_string(h, h2 => @tp.DMCircleShortVideoUrl::read(
                @libpb.BytesReader::from_bytes(h2),
              )) {
                Some(v) => out.push(v)
                None => ()
              }
            _ => ()
          }
        }
        out
      }
      None => []
    }
    let sku_items : Array[@tp.SkuItem] = match origin {
      Some(o) => {
        let m = ext_obj(o, @sem.TENCENT_EXT_SKU)
        match ext_raw_arr(m, "items") {
          Some(arr) => {
            let out : Array[@tp.SkuItem] = []
            for item in arr {
              match item {
                @jsonlib.Json::String(h) =>
                  match decode_hex_string(h, h2 => @tp.SkuItem::read(
                    @libpb.BytesReader::from_bytes(h2),
                  )) {
                    Some(v) => out.push(v)
                    None => ()
                  }
                _ => ()
              }
            }
            out
          }
          None => []
        }
      }
      None => []
    }
    // ---- 反向转换器载体 ----
    let has_tencent_origin = match origin {
      Some(o) =>
        o.platform == @sem.TENCENT_PLATFORM &&
        o.format == "tencent.pb" &&
        !o.extensions.any(e => e.payload_type == @sem.TENCENT_EXT_RESTORED)
      None => false
    }
    let dan_any_ext : String = if t.embed == @sem.TencentEmbedMode::Pure {
      ""
    } else if has_tencent_origin {
      match origin {
        Some(o) if @sem.is_upgrade_lossy(o) => @sem.TENCENT_LOSSY_FLAG
        _ => ""
      }
    } else {
      match t.embed {
        @sem.TencentEmbedMode::Embed => @sem.encode_dan_any(r)
        @sem.TencentEmbedMode::Lossy => @sem.TENCENT_LOSSY_FLAG
        @sem.TencentEmbedMode::Pure => ""
      }
    }
    // ---- 组装 DMComment ----
    let c : @tp.DMComment = {
      ddw_comment_id: id,
      ddw_target_id: match ext_int64(raw, "target_id") {
        Some(v) => v
        None => 0L
      },
      s_content: content,
      // 只从原始扩展回放。**不得**从 Author.id 反推：Author.id 可能是 vuid（字符串
      // 发送者 ID），写进 ddw_uin(int64) 就是往无关字段塞假值（实测 58/58 条踩中）。
      ddw_uin: match ext_int64(raw, "uin") {
        Some(v) => v
        None => 0L
      },
      dw_is_friend: match ext_int(raw, "is_friend") {
        Some(v) => v
        None => 0
      },
      dw_is_op: match ext_int(raw, "is_op") {
        Some(v) => v
        None => 0
      },
      dw_is_self: match ext_int(raw, "is_self") {
        Some(v) => v
        None => 0
      },
      dw_time_point: time_point,
      dw_up_count: match ext_int(signals, "up_count") {
        Some(v) => v
        None => 0
      },
      ddw_post_time: post_time,
      str_nick_name: match ext_str(author, "nick") {
        Some(s) => s
        None => ""
      },
      str_head_url: match ext_str(author, "head_url") {
        Some(s) => s
        None => ""
      },
      str_qqhead_url: match ext_str(author, "qq_head_url") {
        Some(s) => s
        None => ""
      },
      str_gift_url: match ext_str(raw, "gift_url") {
        Some(s) => s
        None => ""
      },
      dw_first_tag: match ext_int(render, "first_tag") {
        Some(v) => v
        None => 0
      },
      highlight_color: match ext_str(color_ext, "highlight_color") {
        Some(s) => s
        None => ""
      },
      str_hlw_level_pic: match ext_str(bubble, "level_pic") {
        Some(s) => s
        None => ""
      },
      str_bubble_id: match ext_str(bubble, "id") {
        Some(s) => s
        None => ""
      },
      str_danmu_back_pic: match ext_str(bubble, "back_pic") {
        Some(s) => s
        None => ""
      },
      str_danmu_back_color: match ext_str(bubble, "back_color") {
        Some(s) => s
        None => ""
      },
      str_danmu_back_head_pic: match ext_str(bubble, "head_pic") {
        Some(s) => s
        None => ""
      },
      dw_hold_time: match ext_int(render, "hold_time") {
        Some(v) => v
        None => 0
      },
      st_gift_info: gift_info,
      vec_voice_data: voice_data,
      vec_image_data: image_data,
      vec_video_data: video_data,
      dw_danmu_content_type: match ext_int(render, "content_type") {
        Some(v) => v
        None => 0
      },
      dw_priority: match ext_int(render, "priority") {
        Some(v) => v
        None => 0
      },
      parent_comment,
      action_info,
      str_color_info_json: color_json,
      rich_id_type: match ext_int(raw, "rich_id_type") {
        Some(v) => v
        None => 0
      },
      hot_type: match ext_int(raw, "hot_type") {
        Some(v) => v
        None => 0
      },
      user_vip_degree: match ext_int(raw, "user_vip_degree") {
        Some(v) => v
        None => 0
      },
      share_item,
      first_info,
      show_weight: match ext_int(signals, "show_weight") {
        Some(v) => v
        None => 0
      },
      content_score: match ext_float(signals, "content_score") {
        Some(v) => v
        None => 0.0F
      },
      data_key: match ext_str(raw, "data_key") {
        Some(s) => s
        None => "id=\{id}"
      },
      vuid: match ext_str(author, "vuid") {
        Some(s) => s
        None => ""
      },
      show_like_type: match ext_int(signals, "show_like_type") {
        Some(v) => v
        None => 0
      },
      report_like_score: match ext_float(signals, "report_like_score") {
        Some(v) => v
        None => 0.0F
      },
      track_type: @tp.TrackType::from_enum(@libpb.Enum(track_val.reinterpret_as_uint())),
      operation_dm_activity_type: match ext_int(operation, "activity_type") {
        Some(v) => v
        None => 0
      },
      operation_data,
      operation_dm_type: match ext_int(operation, "dm_type") {
        Some(v) => v
        None => 0
      },
      effect_id: match ext_str(operation, "effect_id") {
        Some(s) => s
        None => ""
      },
      relate_sku_info: sku_items,
      hide_show_like_background: match ext_bool(raw, "hide_show_like_background") {
        Some(v) => v
        None => false
      },
      boost: match ext_int(raw, "boost") {
        Some(v) => v
        None => 0
      },
      reply_info,
      extra_data: Map([]),
      colors,
      barrage_quality,
      dm_affix,
      block_quality_subtype: match ext_raw_arr(raw, "block_quality_subtype") {
        Some(arr) => {
          let out : Array[Int] = []
          for item in arr {
            match item {
              @jsonlib.Json::Number(n, ..) => out.push(n.to_int())
              _ => ()
            }
          }
          out
        }
        None => []
      },
      dan_any_ext,
      dan_any_client: "",
    }
    // extra_data map 单独构建（Map 字段不能在内联字面量里就地 mutate）
    for entry in (match origin {
      Some(o) => extra_entries(o)
      None => []
    }) {
      c.extra_data[entry.0] = entry.1
    }
    comments.push(c)
    let _ = first
    first = false
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn TencentPbExportSession::step(
  self : TencentPbExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

pub impl @adapter_api.DanmakuTransformer for TencentPbTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = TencentPbExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
/// 扩展对象取数组值
fn ext_raw_arr(
  m : Map[String, @jsonlib.Json],
  key : String,
) -> Array[@jsonlib.Json]? {
  match m.get(key) {
    Some(@jsonlib.Json::Array(a)) => Some(a)
    _ => None
  }
}

///|
/// 从扩展对象里按 key 取 hex 串，解码后交给 reader
fn[T] decode_hex(
  m : Map[String, @jsonlib.Json],
  key : String,
  read : (Bytes) -> T raise,
) -> T? {
  match ext_str(m, key) {
    Some(h) =>
      match hex_to_bytes(h) {
        Some(b) => {
          let r : Result[T?, Error] = try Ok(Some(read(b))) catch {
            _ => Ok(None)
          }
          match r {
            Ok(v) => v
            Err(_) => None
          }
        }
        None => None
      }
    None => None
  }
}

///|
/// hex 串直接解码（无外层对象）
fn[T] decode_hex_string(h : String, read : (Bytes) -> T raise) -> T? {
  match hex_to_bytes(h) {
    Some(b) => {
      let r : Result[T?, Error] = try Ok(Some(read(b))) catch {
        _ => Ok(None)
      }
      match r {
        Ok(v) => v
        Err(_) => None
      }
    }
    None => None
  }
}

///|
/// extra_data 条目还原（tencent.extra_data.entries → Map[Int, Any]）
fn extra_entries(o : @v3.OriginRecord) -> Array[(Int, @tp.Any)] {
  let m = ext_obj(o, @sem.TENCENT_EXT_EXTRA_DATA)
  let out : Array[(Int, @tp.Any)] = []
  match ext_raw_arr(m, "entries") {
    Some(arr) =>
      for item in arr {
        match item {
          @jsonlib.Json::Object(e) => {
            let key = match ext_int(e, "key") {
              Some(k) => k
              None => 0
            }
            let type_url = match ext_str(e, "type_url") {
              Some(s) => s
              None => ""
            }
            let value = match ext_str(e, "value_hex") {
              Some(h) =>
                match hex_to_bytes(h) {
                  Some(b) => b
                  None => Bytes::make(0, b'\x00')
                }
              None => Bytes::make(0, b'\x00')
            }
            out.push((key, { type_url, value, }))
          }
          _ => ()
        }
      }
    None => ()
  }
  out
}

///|
pub fn TencentPbExportSession::new_with_config(
  t : TencentPbTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> TencentPbExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(@adapter_api.ExportEmbedPolicy::Lossy) =>
      TencentPbTransformer::with_options(@sem.TencentEmbedMode::Lossy)
    Some(@adapter_api.ExportEmbedPolicy::Embed) =>
      TencentPbTransformer::with_options(@sem.TencentEmbedMode::Embed)
    Some(@adapter_api.ExportEmbedPolicy::Pure) =>
      TencentPbTransformer::with_options(@sem.TencentEmbedMode::Pure)
    None => t
  }
  TencentPbExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for TencentPbTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = TencentPbExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
