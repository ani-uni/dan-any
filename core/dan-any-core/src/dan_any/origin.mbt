///| 标准扩展：标记 OriginRecord 的语义由 dan_any 内嵌载体无损还原。
pub const RESTORED_CARRIER_EXT_TYPE : String = "dan_any.restored_carrier"

///| 内嵌还原来源的标准保真备注。
pub const RESTORED_FIDELITY_NOTE : String = "标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"

///| 来源分类：用于导出侧按确定优先级选择主来源（Native > Restored > Foreign）。
#derive(Eq, Debug)
pub(all) enum OriginKind {
  Native
  Restored
  Foreign
}

///| 导出单条记录时的内嵌载体动作。
#derive(Eq, Debug)
pub(all) enum CarrierAction {
  Omit
  Lossy
  Embed
}

///| 构造标准恢复载体标记扩展。
pub fn make_restored_carrier_ext(
  platform : String,
  carrier : String,
) -> @v3.ExtensionPayload {
  let payload = @json_ext.jobj([("carrier", @json.Json::string(carrier))]).stringify()
  {
    platform,
    payload_type: RESTORED_CARRIER_EXT_TYPE,
    version: 1U,
    data: @utf8.encode(payload),
  }
}

///| 来源是否由 dan_any 内嵌载体恢复。
pub fn is_restored_origin(o : @v3.OriginRecord) -> Bool {
  o.extensions.iter().any(e => e.payload_type == RESTORED_CARRIER_EXT_TYPE)
}

///| 构造内嵌恢复记录的标准 OriginRecord 与 OriginLink。
///| 统一契约：不建立外层平台身份（source_danmaku=None、source_author=None、剥离 dan_any.platform_id），
///| origin_id 固定使用 `restored:<record.id>`，并固定写入 `dan_any.restored_carrier`。
pub fn build_restored_origin(
  platform~ : String,
  format~ : String,
  adapter_id~ : String,
  adapter_version~ : String,
  restored~ : @v3.DanmakuRecord,
  media_id~ : String = "",
  carrier~ : String = DAN_ANY_KEY,
  ordinal~ : Int = 0,
  locator~ : @v3.RecordLocator? = None,
  raw~ : @v3.RawBlobRef? = None,
  extra_extensions~ : Array[@v3.ExtensionPayload] = [],
) -> (@v3.OriginRecord, @v3.OriginLink) {
  let origin_id = @identity.origin_id_v1(
    platform,
    media_id~,
    danmaku_id="restored:\{restored.id}",
    author_id="anonymous",
  )
  let source_media : @v3.MediaIdentifier? = if media_id != "" {
    Some({ platform, media_id })
  } else {
    None
  }
  let extensions : Array[@v3.ExtensionPayload] = []
  for e in extra_extensions {
    if e.payload_type != @json_ext.PLATFORM_ID_EXT_TYPE &&
      e.payload_type != RESTORED_CARRIER_EXT_TYPE {
      extensions.push(e)
    }
  }
  extensions.push(make_restored_carrier_ext(platform, carrier))
  let origin : @v3.OriginRecord = {
    id: origin_id,
    platform,
    format,
    source_media,
    source_danmaku: None,
    source_author: None,
    adapter_id,
    adapter_version,
    fidelity: Some({
      byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
      semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
      note: Some(RESTORED_FIDELITY_NOTE),
    }),
    imported_at_ms: None,
    extensions,
  }
  let effective_locator : @v3.RecordLocator = match locator {
    Some(loc) => loc
    None =>
      {
        locator: @v3.RecordLocator_Locator::Ordinal(
          ordinal.reinterpret_as_uint(),
        ),
      }
  }
  let link : @v3.OriginLink = {
    record_id: restored.id,
    origins: [{ origin_id, locator: Some(effective_locator), raw }],
  }
  (origin, link)
}

///| 按自定义平台/格式谓词判断来源类别。
pub fn classify_origin_with(
  o : @v3.OriginRecord,
  is_native_format : (@v3.OriginRecord) -> Bool,
) -> OriginKind {
  if is_native_format(o) {
    if is_restored_origin(o) {
      OriginKind::Restored
    } else {
      OriginKind::Native
    }
  } else {
    OriginKind::Foreign
  }
}

///| 按 (platform, format) 判断来源类别。
pub fn classify_origin(
  o : @v3.OriginRecord,
  platform : String,
  format : String,
) -> OriginKind {
  classify_origin_with(o, x => x.platform == platform && x.format == format)
}

///| 可选来源分类（None 视为 Foreign）。
pub fn classify_origin_opt_with(
  origin : @v3.OriginRecord?,
  is_native_format : (@v3.OriginRecord) -> Bool,
) -> OriginKind {
  match origin {
    Some(o) => classify_origin_with(o, is_native_format)
    None => OriginKind::Foreign
  }
}

///| 可选来源分类（按 platform/format，None 视为 Foreign）。
pub fn classify_origin_opt(
  origin : @v3.OriginRecord?,
  platform : String,
  format : String,
) -> OriginKind {
  match origin {
    Some(o) => classify_origin(o, platform, format)
    None => OriginKind::Foreign
  }
}

///| 来源优先级数值：Native(2) > Restored(1) > Foreign(0)。
pub fn origin_kind_rank(kind : OriginKind) -> Int {
  match kind {
    OriginKind::Native => 2
    OriginKind::Restored => 1
    OriginKind::Foreign => 0
  }
}

///| 构建 origin_id → OriginRecord 哈希索引（O(N)）。
pub fn index_origins_by_id(
  origins : Array[@v3.OriginRecord],
) -> Map[String, @v3.OriginRecord] {
  let out : Map[String, @v3.OriginRecord] = Map([])
  for o in origins {
    if !out.contains(o.id) {
      out[o.id] = o
    }
  }
  out
}

///| O(N) 按自定义格式谓词为每条记录选择导出主来源（Native > Restored > Foreign，同级保留先出现者）。
pub fn select_primary_origins_by(
  batch : @v3.DanmakuBundle,
  is_native_format : (@v3.OriginRecord) -> Bool,
) -> Map[String, @v3.OriginRecord] {
  let by_id = index_origins_by_id(batch.origins)
  let selected : Map[String, @v3.OriginRecord] = Map([])
  let ranks : Map[String, Int] = Map([])
  for link in batch.origin_links {
    for att in link.origins {
      match by_id.get(att.origin_id) {
        Some(o) => {
          let r = origin_kind_rank(classify_origin_with(o, is_native_format))
          match ranks.get(link.record_id) {
            Some(existing_rank) =>
              if r > existing_rank {
                selected[link.record_id] = o
                ranks[link.record_id] = r
              }
            None => {
              selected[link.record_id] = o
              ranks[link.record_id] = r
            }
          }
        }
        None => ()
      }
    }
  }
  selected
}

///| O(N) 按 (platform, format) 为每条记录选择导出主来源（Native > Restored > Foreign）。
pub fn select_primary_origins(
  batch : @v3.DanmakuBundle,
  platform : String,
  format : String,
) -> Map[String, @v3.OriginRecord] {
  select_primary_origins_by(
    batch,
    o => o.platform == platform && o.format == format,
  )
}

///| 统一导出载体决策矩阵：
///| - Pure：始终 Omit
///| - Native：升级有损（is_upgrade_lossy）写 Lossy，其余 Omit
///| - Restored / Foreign：按 Embed→Embed、Lossy→Lossy、Pure→Omit
pub fn resolve_carrier_action(
  origin : @v3.OriginRecord?,
  kind : OriginKind,
  policy : @adapter_api.ExportEmbedPolicy,
) -> CarrierAction {
  match policy {
    @adapter_api.ExportEmbedPolicy::Pure => CarrierAction::Omit
    _ =>
      match kind {
        OriginKind::Native =>
          match origin {
            Some(o) if is_upgrade_lossy(o) => CarrierAction::Lossy
            _ => CarrierAction::Omit
          }
        OriginKind::Restored | OriginKind::Foreign =>
          match policy {
            @adapter_api.ExportEmbedPolicy::Embed => CarrierAction::Embed
            @adapter_api.ExportEmbedPolicy::Lossy => CarrierAction::Lossy
            @adapter_api.ExportEmbedPolicy::Pure => CarrierAction::Omit
          }
      }
  }
}
