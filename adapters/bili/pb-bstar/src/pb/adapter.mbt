// bilibili.tv / bili-intl / bili 东南亚（bstar / com.bstar.intl）PB 适配器。
//
// == 定位：bili-pb 的 bstar 变体（source=bstar）==
// bstar 与 bili 的技术栈基本同构（仅账号体系不同，其余是翻译层）：
// - 线格式完全相同：`bilibili.community.service.dm.v1.DmSegMobileReply`
// - 字段语义沿用 bili 口径（mode/pool/attr/weight/ctime 等）
// 本模块**不重复实现解析/导出逻辑**，只把 bili-pb 的产物做一次身份翻译：
//   platform "bili"→"bstar"、format "bili.pb"→"bili.pb.bstar"、
//   adapter_id "dan_any.adapter.bili-pb"→"dan_any.adapter.bili-pb-bstar"、
//   扩展载荷前缀 "bili."→"bstar."、权重算法 "dan_any.bili.convert"→"dan_any.bstar.convert"。
// 导出时反向翻译回 bili 身份，再委托 bili-pb 的转换器。
//
// == 载体 ==
// `GET https://api.bilibili.tv/dm/web/list?s_locale&platform=web&oid&type=1|2&segment_index`
// 成功返回 `application/octet-stream`（DmSegMobileReply，360 s 分段）；JSON 仅是错误信封。

///|
pub const BILI_PB_BSTAR_ID : String = "dan_any.adapter.bili-pb-bstar"

///|
const BILI_PB_BSTAR_VERSION : String = "0.1.0"

///|
pub const BILI_PB_BSTAR_TRANSFORMER_ID : String = "dan_any.transformer.bili-pb-bstar"

///|
pub const BSTAR_PLATFORM : String = "bstar"

///|
pub const BSTAR_WEIGHT_ALGO : String = "dan_any.bstar.convert"

///|
/// bstar 平台名 ↔ bili 平台名。
fn map_platform_name(p : String, to_bstar : Bool) -> String {
  if to_bstar {
    if p == @bilisem.BILI_PLATFORM {
      BSTAR_PLATFORM
    } else {
      p
    }
  } else {
    if p == BSTAR_PLATFORM {
      @bilisem.BILI_PLATFORM
    } else {
      p
    }
  }
}

///|
/// 前缀互换（`bili.` ↔ `bstar.`）。
fn swap_prefix(s : String, from : String, to : String) -> String {
  if s.has_prefix(from) {
    to + s[from.length():].to_owned()
  } else {
    s
  }
}

///|
fn map_format_name(f : String, to_bstar : Bool) -> String {
  if to_bstar {
    if f == "bili.pb" {
      "bili.pb.bstar"
    } else {
      f
    }
  } else {
    if f == "bili.pb.bstar" {
      "bili.pb"
    } else {
      f
    }
  }
}

///|
fn map_adapter_id(id : String, to_bstar : Bool) -> String {
  if to_bstar {
    if id == "dan_any.adapter.bili-pb" {
      BILI_PB_BSTAR_ID
    } else {
      id
    }
  } else {
    if id == BILI_PB_BSTAR_ID {
      "dan_any.adapter.bili-pb"
    } else {
      id
    }
  }
}

///|
fn map_weight_algo(id : String, to_bstar : Bool) -> String {
  if to_bstar {
    if id == "dan_any.bili.convert" {
      BSTAR_WEIGHT_ALGO
    } else {
      id
    }
  } else {
    if id == BSTAR_WEIGHT_ALGO {
      "dan_any.bili.convert"
    } else {
      id
    }
  }
}

///|
fn map_identifier(id : @v3.Identifier?, to_bstar : Bool) -> @v3.Identifier? {
  match id {
    Some(i) =>
      if i.id == "" {
        None
      } else {
        Some({ domain: map_platform_name(i.domain, to_bstar), id: i.id })
      }
    None => None
  }
}

///|
fn map_media(m : @v3.MediaIdentifier?, to_bstar : Bool) -> @v3.MediaIdentifier? {
  match m {
    Some(x) =>
      Some({ platform: map_platform_name(x.platform, to_bstar), media_id: x.media_id })
    None => None
  }
}

///|
fn ident_id(i : @v3.Identifier?) -> String {
  match i {
    Some(x) => x.id
    None => ""
  }
}

///|
/// 来源记录身份翻译。`recompute_id=true`（导入方向）时按目标 platform 重算 OriginID，
/// 防止 bstar 与 bili 两套体系的同一 dmid/mid 产生相同 OriginID。
/// 无 media 注入时材料与 bili-pb 一致：media_id=dmid(id_str)、author_id=mid_hash；
/// 有 media 注入时改为 media_id=<注入媒体>、danmaku_id=<dmid>，使 ID 绑定到具体视频。
fn map_extensions(
  exts : Array[@v3.ExtensionPayload],
  to_bstar : Bool,
) -> Array[@v3.ExtensionPayload] {
  exts.map(e => {
    let payload_type = if e.payload_type.has_prefix("dan_any.") {
      e.payload_type
    } else {
      swap_prefix(
        e.payload_type,
        if to_bstar { "bili." } else { "bstar." },
        if to_bstar { "bstar." } else { "bili." },
      )
    }
    { payload_type, data: e.data }
  })
}

fn map_origin_meta(
  m : @v3.OriginMeta,
  to_bstar : Bool,
  media_override : String,
) -> @v3.OriginMeta {
  let platform = map_platform_name(m.platform, to_bstar)
  let source_media : @v3.MediaIdentifier? = if media_override != "" {
    Some({ platform, media_id: media_override })
  } else {
    map_media(m.source_media, to_bstar)
  }
  {
    platform,
    format: map_format_name(m.format, to_bstar),
    source_media,
    adapter_id: map_adapter_id(m.adapter_id, to_bstar),
    adapter_version: m.adapter_version,
    default_fidelity: m.default_fidelity,
    extensions: map_extensions(m.extensions, to_bstar),
  }
}

fn map_origin(
  o : @v3.OriginRecord,
  orig_metas : Array[@v3.OriginMeta],
  to_bstar : Bool,
  recompute_id : Bool,
  media_override : String,
  fallback_danmaku_id : String,
) -> @v3.OriginRecord {
  let orig_platform = @json_ext.origin_platform(orig_metas, o)
  let orig_format = @json_ext.origin_format(orig_metas, o)
  let orig_media = @json_ext.origin_source_media(orig_metas, o)
  let platform = map_platform_name(orig_platform, to_bstar)
  let source_danmaku = map_identifier(o.source_danmaku, to_bstar)
  let source_author = map_identifier(o.source_author, to_bstar)
  let source_media : @v3.MediaIdentifier? = if media_override != "" {
    let sm : @v3.MediaIdentifier = { platform, media_id: media_override }
    Some(sm)
  } else {
    map_media(orig_media, to_bstar)
  }
  // 仅对 bili-pb 产物重算（bili.xml/command/up 的 OriginID 材料不同，不可套用）
  let should_recompute = recompute_id &&
    orig_platform == @bilisem.BILI_PLATFORM &&
    orig_format == "bili.pb"
  let is_restored = @dan_any.is_restored_origin(o)
  let restored_media_id = if media_override != "" {
    media_override
  } else {
    match source_media {
      Some(m) => m.media_id
      None => ""
    }
  }
  let id = if recompute_id && is_restored {
    @identity.origin_id_v1(
      platform,
      media_id=restored_media_id,
      danmaku_id="restored:" + fallback_danmaku_id,
      author_id="anonymous",
    )
  } else if should_recompute {
    let dmid = ident_id(source_danmaku)
    let danmaku_material = if dmid != "" { dmid } else { fallback_danmaku_id }
    if media_override != "" {
      @identity.origin_id_v1(
        platform,
        media_id=media_override,
        danmaku_id=danmaku_material,
        author_id=ident_id(source_author),
      )
    } else {
      @identity.origin_id_v1(
        platform,
        media_id=danmaku_material,
        author_id=ident_id(source_author),
      )
    }
  } else {
    o.id
  }
  {
    id,
    meta_index: o.meta_index,
    source_danmaku,
    source_author,
    fidelity: o.fidelity,
    imported_at_ms: o.imported_at_ms,
    extensions: map_extensions(o.extensions, to_bstar),
    platform_id: o.platform_id,
  }
}

///|
fn map_signal(s : @v3.WeightSignal, to_bstar : Bool) -> @v3.WeightSignal {
  {
    target_record_id: s.target_record_id,
    value: s.value,
    algorithm_id: map_weight_algo(s.algorithm_id, to_bstar),
    algorithm_version: s.algorithm_version,
    computed_at_ms: s.computed_at_ms,
  }
}

///|
fn map_danmaku(d : @v3.Danmaku?, to_bstar : Bool) -> @v3.Danmaku? {
  match d {
    Some(x) =>
      Some({
        time: x.time,
        author: match x.author {
          Some(a) => Some({ id: map_identifier(a.id, to_bstar) })
          None => None
        },
        classification: x.classification,
        appearance: x.appearance,
        content: x.content,
        send_time: x.send_time,
      })
    None => None
  }
}

///|
/// 记录身份翻译：author.id.domain 跟随平台；author 变化会参与语义摘要，故重算 digest。
fn map_record(rec : @v3.DanmakuRecord, to_bstar : Bool) -> @v3.DanmakuRecord {
  let data = map_danmaku(rec.data, to_bstar)
  {
    id: rec.id,
    data,
    content_digest: match data {
      Some(d) => Some(@digest.semantic_digest(d))
      None => None
    },
  }
}

///|
/// 导入方向：bili → bstar。records（author.domain + digest）、origins（含 OriginID 重算）、
/// weight 信号全部转 bstar；OriginLink 的 origin_id 同步重映射，避免指向 bili OriginID。
/// `media_id` 非空时绑定到请求媒体（web PB 载荷不含 oid），并参与 OriginID 材料。
pub fn map_batch_import(
  batch : @v3.DanmakuBundle,
  media_id : String,
) -> @v3.DanmakuBundle {
  // origin_id → record_id（无来源 danmaku_id 时用记录 id 作 OriginID 材料，与 bili-pb 对齐）
  let record_of_origin : Map[String, String] = Map([])
  for l in batch.origin_links {
    for a in l.origins {
      record_of_origin[a.origin_id] = l.record_id
    }
  }
  let new_metas = batch.origin_metas.map(m => map_origin_meta(m, true, media_id))
  let new_origins = batch.origins.map(o => map_origin(
    o,
    batch.origin_metas,
    true,
    true,
    media_id,
    match record_of_origin.get(o.id) {
      Some(r) => r
      None => ""
    },
  ))
  let id_map : Map[String, String] = Map([])
  let mut i = 0
  while i < batch.origins.length() {
    id_map[batch.origins[i].id] = new_origins[i].id
    i += 1
  }
  let new_links : Array[@v3.OriginLink] = batch.origin_links.map(l => {
    let link : @v3.OriginLink = {
      record_id: l.record_id,
      origins: l.origins.map(a => {
        let att : @v3.OriginAttachment = {
          origin_id: match id_map.get(a.origin_id) {
            Some(x) => x
            None => a.origin_id
          },
          locator: a.locator,
          raw: a.raw,
        }
        att
      }),
    }
    link
  })
  // 保留 delegate 的损失明细，但把 notes 标记为 bstar 翻译层产物（避免 bili 文案误导）
  let note_prefix = "bstar 别名层：platform/来源/扩展前缀/OriginID 已翻译为 bstar"
  let preservation : @v3.PreservationReport? = match batch.preservation {
    Some(p) =>
      Some({
        field_losses: p.field_losses,
        note: Some(
          match p.note {
            Some(n) => note_prefix + "\n" + n
            None => note_prefix
          },
        ),
      })
    None => Some({ field_losses: [], note: Some(note_prefix) })
  }
  {
    records: batch.records.map(r => map_record(r, true)),
    origins: new_origins,
    origin_links: new_links,
    attachments: batch.attachments,
    preservation,
    weight_signals: batch.weight_signals.map(s => map_signal(s, true)),
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: new_metas,
  }
}

///|
/// 导出方向：只把 origins 的身份/扩展前缀翻回 bili（供 bili-pb 识别原生来源并读取
/// bili.origin_mode/bili.attr 等）；records 与 weight 信号保持 bstar 身份，
/// 这样跨格式内嵌的 DanmakuRecord 里 author.id.domain 仍是 bstar。
pub fn map_batch_export(batch : @v3.DanmakuBundle) -> @v3.DanmakuBundle {
  {
    records: batch.records,
    origins: batch.origins.map(o => map_origin(o, batch.origin_metas, false, false, "", "")),
    origin_links: batch.origin_links,
    attachments: batch.attachments,
    preservation: batch.preservation,
    weight_signals: batch.weight_signals,
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: batch.origin_metas.map(m => map_origin_meta(m, false, "")),
  }
}

///|
/// bstar PB 适配器（薄翻译层）。`media_id` 可选：web PB 载荷不含请求 oid，
/// 由调用方注入以绑定 source_media 并进入 OriginID 材料。
pub struct BiliPbBstarAdapter {
  media_id : String
}

///|
pub fn BiliPbBstarAdapter::new() -> Self {
  { media_id: "" }
}

///|
pub fn BiliPbBstarAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
pub impl @adapter_api.DanmakuAdapter for BiliPbBstarAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: BILI_PB_BSTAR_ID, version: BILI_PB_BSTAR_VERSION, platform: "bili", carrier: "pb", format_version: None, source: Some("bstar"), }
}

///|
/// detect 完全委托 bili-pb（wire 同构；结果只是提示，宿主按平台上下文选择）。
pub impl @adapter_api.DanmakuAdapter for BiliPbBstarAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  @adapter_api.DanmakuAdapter::detect(@bili_pb.BiliPbAdapter::new(), bytes)
}

///|
/// 导入：委托 bili-pb，再把来源身份 bili→bstar。
pub impl @adapter_api.DanmakuAdapter for BiliPbBstarAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  if bytes.length() == 0 {
    raise @adapter_api.AdapterError::MalformedInput("bili.pb.bstar 输入为空")
  }
  let inner = @bili_pb.BiliPbAdapter::new()
  let decoded : Result[@v3.DanmakuBundle, Error] = try {
    Ok(@adapter_api.DanmakuAdapter::import_bytes(inner, bytes, idp))
  } catch {
    e => Err(e)
  }
  match decoded {
    Ok(batch) => map_batch_import(batch, self.media_id)
    Err(e) => {
      if e is @adapter_api.AdapterError::LossyReimportRejected(_) {
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "bili.pb.bstar 有损转换产物不允许反向还原",
        )
      }
      if e is @adapter_api.AdapterError::UnsupportedFeature(_) {
        raise @adapter_api.AdapterError::UnsupportedFeature(
          "bili.pb.bstar 存在不支持的 PB 特性",
        )
      }
      raise @adapter_api.AdapterError::MalformedInput("bili.pb.bstar 解码失败")
    }
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for BiliPbBstarAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for BiliPbBstarAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let media_id = @adapter_api.decode_media_id_import_option(
    @adapter_api.DanmakuAdapter::info(self).id,
    config,
  )
  let target = match media_id {
    Some(id) => BiliPbBstarAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
