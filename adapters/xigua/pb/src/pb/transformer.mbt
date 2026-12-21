// 西瓜视频 PB 导出转换器。
// 三条路由：
// 1. 原生来源且非还原标记 → 按生成的 Danmaku 类型重建 PB（已知字段原值；未知字段在
//    重新序列化时按 proto3 规则省略——原始字节仍在 DanmakuBundle 附件中可恢复）。
// 2. 跨格式/无来源 → per-record dan_any(1000)=hex(DanmakuRecord)。
// 3. 升级有损/Lossy → dan_any_lossy(1001)="lossy"，重导入拒绝。

///|
fn position_i64(rec : @v3.DanmakuRecord) -> Int64 {
  match rec.data {
    Some(d) =>
      match d.time {
        Some(t) => t.position_ms.to_int64()
        None => 0L
      }
    None => 0L
  }
}

///|
fn color_text(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.color_argb {
                Some(c) => @sem.argb_to_text_color(c)
                None => ""
              }
            None => ""
          }
        None => ""
      }
    None => ""
  }
}

///|
fn author_i64(rec : @v3.DanmakuRecord) -> Int64 {
  match rec.data {
    Some(d) =>
      match d.author {
        Some(a) =>
          match a.id {
            Some(id) =>
              match @json_ext.parse_int64_str(id.id) {
                Some(n) => n
                None => 0L
              }
            None => 0L
          }
        None => 0L
      }
    None => 0L
  }
}

///|
fn record_id_i64(rec : @v3.DanmakuRecord) -> Int64 {
  match @json_ext.parse_int64_str(rec.id) {
    Some(n) => n
    None => 0L
  }
}


///|
/// 标准 gradient.stops → xigua 的 0xRRGGBB 串数组（供跨格式导出）
fn gradient_colors_text(rec : @v3.DanmakuRecord) -> Array[String] {
  let out : Array[String] = []
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) =>
              match f.gradient {
                Some(g) =>
                  for stop in g.stops {
                    out.push(@sem.argb_to_text_color(stop.color_argb))
                  }
                None => ()
              }
            None => ()
          }
        None => ()
      }
    None => ()
  }
  out
}
///|
/// 单条记录 → PB Danmaku
fn danmaku_of(
  metas : Array[@v3.OriginMeta],
  rec : @v3.DanmakuRecord,
  origin : @v3.OriginRecord?,
  policy : @adapter_api.ExportEmbedPolicy,
) -> @xpb.Danmaku {
  let d : @xpb.Danmaku = Default::default()
  d.danmaku_id = record_id_i64(rec)
  d.text = @text.record_text(rec)
  d.offset_time = position_i64(rec)
  d.text_color = color_text(rec)
  d.gradient_colors = gradient_colors_text(rec)
  let ui : @xpb.UserInfo = Default::default()
  ui.user_id = author_i64(rec)
  d.user_info = Some(ui)
  let kind = @dan_any.classify_origin_opt(metas, origin,
    @sem.XIGUA_PLATFORM,
    "xigua.pb",
  )
  match @dan_any.resolve_carrier_action(origin, kind, policy, metas~) {
    @dan_any.CarrierAction::Omit => ()
    @dan_any.CarrierAction::Lossy => d.dan_any_lossy = @sem.XIGUA_LOSSY_FLAG
    @dan_any.CarrierAction::Embed => {
      d.dan_any = try {
        @sem.encode_dan_any(rec)
      } catch {
        _ => @sem.XIGUA_LOSSY_FLAG
      }
    }
  }
  d
}

///|
fn has_lossy_flag(bytes : Bytes) -> Bool {
  let r : Result[@xpb.DanmakuPageListResponse, Error] = try {
    Ok(@xpb.DanmakuPageListResponse::read(@lib.BytesReader::from_bytes(bytes)))
  } catch {
    _ => Err(Failure("bad pb"))
  }
  match r {
    Ok(page) => page.data.any(d => d.dan_any_lossy != "" || d.dan_any == @sem.XIGUA_LOSSY_FLAG)
    Err(_) => false
  }
}

///|
/// xigua pb 弹幕导出转换器。
#derive(Eq)
pub struct XiguaPbTransformer {
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn XiguaPbTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed }
}

///|
pub fn XiguaPbTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for XiguaPbTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: "dan_any.transformer.xigua-pb",
    version: XIGUA_PB_ADAPTER_VERSION,
    platform: "xigua", carrier: "pb", format_version: None, source: None,
  }
}

///|
/// 分片导出会话：状态由闭包捕获（游标 + 原始循环的局部变量），每片最多处理 budget 条记录。
pub struct XiguaPbExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn XiguaPbExportSession::new_with_state(
  t : XiguaPbTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> XiguaPbExportSession raise {

  ignore(t)
  let selected = @dan_any.select_primary_origins(
    batch,
    @sem.XIGUA_PLATFORM,
    "xigua.pb",
  )
  let page : @xpb.DanmakuPageListResponse = Default::default()
  let items : Array[@xpb.Danmaku] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {

  page.data = items
  page.has_more = false
  page.next_offset_time = 0L
  let base : @xpb.BaseResponse = Default::default()
  base.status_code = 0
  base.status_message = "success"
  page.base_resp = Some(base)
  let buf : @buffer.Buffer = Buffer()
  page.write(buf)
  let bytes = buf.to_bytes()
  if has_lossy_flag(bytes) {
    // 自身导出若含 lossy 标记，重导入必须拒绝——这里仅做防御检查（正常策略不会触发）
    ()
  }
  bytes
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
      let rec = batch.records[cursor]
      cursor = cursor + 1

    @progress.report_advance()
    let origin : @v3.OriginRecord? = selected.get(rec.id)
    items.push(danmaku_of(batch.origin_metas, rec, origin, policy))
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn XiguaPbExportSession::step(
  self : XiguaPbExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub fn XiguaPbExportSession::new(t : XiguaPbTransformer, batch : @v3.DanmakuBundle) -> XiguaPbExportSession raise {
  XiguaPbExportSession::new_with_state(t, batch, t.embed)
}

pub impl @adapter_api.DanmakuTransformer for XiguaPbTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  XiguaPbTransformer::export_with_policy(self, batch, self.embed)
}

///|
pub fn XiguaPbTransformer::export_with_policy(
  self : XiguaPbTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  export_with_policy(self, batch, policy)
}

///|
fn export_with_policy(
  t : XiguaPbTransformer,
  batch : @v3.DanmakuBundle,
  policy : @adapter_api.ExportEmbedPolicy,
) -> Bytes raise {
  let session = XiguaPbExportSession::new_with_state(t, batch, policy)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }}

///|
pub fn XiguaPbExportSession::new_with_config(
  t : XiguaPbTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> XiguaPbExportSession raise {
  let policy_opt = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let policy = match policy_opt {
    Some(p) => p
    None => t.embed
  }
  XiguaPbExportSession::new_with_state(t, batch, policy)
}

///|
pub impl @adapter_api.DanmakuTransformer for XiguaPbTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = XiguaPbExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
