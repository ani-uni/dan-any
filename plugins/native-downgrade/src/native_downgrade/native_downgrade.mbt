// 高级弹幕降级插件：按记录关联来源的 platform 自动分发到已注入的各适配器降级函数，
// 把 content.native 投影为纯文本（TEXT）或有限富文本（RICH_TEXT）。
// 跨模块调用按平台分组批量执行，避免逐条记录往返序列化开销。

///|
pub const NATIVE_DOWNGRADE_PLUGIN_ID : String = "dan_any.plugin.native-downgrade"

///|
const PLUGIN_VERSION : String = "0.1.0"

///| 已注入的平台批量降级函数表（供组件 ABI 的 run_plugin 使用）。
let injected_downgrades : Ref[Map[String, @adapter_api.NativeDowngradeBatchFn]] = Ref(
  Map([]),
)

///| 注册单个平台的单条降级函数（同 platform 后注册覆盖先注册）。
pub fn register_downgrade(
  platform : String,
  f : @adapter_api.NativeDowngradeFn,
) -> Unit {
  injected_downgrades.val[platform] = @adapter_api.lift_single_downgrade(f)
}

///| 注册跨模块批量二进制降级回调（供 JS/WASM 组件 ABI 按需注入单个适配器或总表）。
pub fn register_downgrade_bytes(
  platform : String,
  handler : (Bytes) -> Bytes,
) -> Unit {
  injected_downgrades.val[platform] = @adapter_api.wrap_downgrade_batch_bytes_fn(
    handler,
  )
}

///| 把 Registry 中已注册的降级函数全部注入插件。
pub fn register_downgrades_from_registry(
  registry : @adapter_api.Registry,
) -> Unit {
  for platform in registry.list_native_downgrades() {
    match registry.get_native_downgrade(platform) {
      Some(f) => injected_downgrades.val[platform] = @adapter_api.lift_single_downgrade(f)
      None => ()
    }
  }
}

///| 清空已注入的降级函数表。
pub fn clear_downgrades() -> Unit {
  injected_downgrades.val = Map([])
}

///| 查询当前已注入降级函数的平台列表。
pub fn registered_platforms() -> Array[String] {
  injected_downgrades.val.keys().collect()
}

///| 输出：降级后的批次 + 报告。
pub(all) struct NativeDowngradeOutcome {
  batch : @v3.DanmakuBundle
  report : @v3.NativeDowngradeReport
}

///| 判定字节序列能否无损解码为可展示的 UTF-8 文本（拒绝非法 UTF-8、空串及非空白 C0/C1/DEL 控制字符）。
pub fn printable_utf8(bytes : Bytes) -> String? {
  if bytes.length() == 0 {
    return None
  }
  let text : String = try @utf8.decode(bytes.clamped_view()) catch {
    _ => return None
  }
  if text.trim().is_empty() {
    return None
  }
  for ch in text {
    let c = ch.to_int()
    if c == 0x7F ||
      (c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D) ||
      (c >= 0x80 && c <= 0x9F) {
      return None
    }
  }
  Some(text)
}

///| 构建 origin_id → OriginRecord 索引。
fn index_origins(batch : @v3.DanmakuBundle) -> Map[String, @v3.OriginRecord] {
  let by_id : Map[String, @v3.OriginRecord] = Map([])
  for o in batch.origins {
    by_id[o.id] = o
  }
  by_id
}

///| 构建 record_id → OriginRecord 列表索引。
fn index_origins_by_record(
  batch : @v3.DanmakuBundle,
) -> Map[String, Array[@v3.OriginRecord]] {
  let origin_by_id = index_origins(batch)
  let out : Map[String, Array[@v3.OriginRecord]] = Map([])
  for link in batch.origin_links {
    let list : Array[@v3.OriginRecord] = match out.get(link.record_id) {
      Some(v) => v
      None => {
        let fresh : Array[@v3.OriginRecord] = []
        out[link.record_id] = fresh
        fresh
      }
    }
    for att in link.origins {
      match origin_by_id.get(att.origin_id) {
        Some(o) => list.push(o)
        None => ()
      }
    }
  }
  out
}

///| 按目标把降级文字块投影为 DanmakuContent_Body。
fn build_body(
  blocks : Array[@adapter_api.NativeDowngradeBlock],
  is_rich : Bool,
) -> @v3.DanmakuContent_Body {
  if is_rich {
    let rt_blocks : Array[@v3.RichTextBlock] = Array(capacity=blocks.length() * 2)
    for i = 0; i < blocks.length(); i = i + 1 {
      if i > 0 {
        rt_blocks.push({ block: @v3.RichTextBlock_Block::Text("\n") })
      }
      rt_blocks.push({ block: @v3.RichTextBlock_Block::Text(blocks[i].text) })
    }
    @v3.DanmakuContent_Body::RichText({ blocks: rt_blocks })
  } else if blocks.length() == 1 {
    @v3.DanmakuContent_Body::Text(blocks[0].text)
  } else {
    let sb = StringBuilder()
    for i = 0; i < blocks.length(); i = i + 1 {
      if i > 0 {
        sb.write_string("\n")
      }
      sb.write_string(blocks[i].text)
    }
    @v3.DanmakuContent_Body::Text(sb.to_string())
  }
}

///| 构造降级后的 Appearance：位置统一滚动；RICH_TEXT 模式下合并载荷提取的字体样式。
fn build_appearance(
  existing : @v3.Appearance?,
  blocks : Array[@adapter_api.NativeDowngradeBlock],
  is_rich : Bool,
) -> @v3.Appearance {
  let base_font : @v3.FontStyle? = match existing {
    Some(a) => a.font
    None => None
  }
  if !is_rich {
    return { placement: @v3.PLACEMENT_SCROLL_RTL, font: base_font }
  }
  let mut size_px : UInt? = None
  let mut color_argb : UInt? = None
  let mut opacity : UInt? = None
  let mut bold : Bool? = None
  for b in blocks {
    if size_px is None && b.size_px is Some(_) {
      size_px = b.size_px
    }
    if color_argb is None {
      match b.color_argb {
        Some(c) =>
          color_argb = Some(
            if (c & 0xFF000000U) == 0U { c | 0xFF000000U } else { c },
          )
        None => ()
      }
    }
    if opacity is None && b.opacity is Some(_) {
      opacity = b.opacity
    }
    if bold is None && b.bold is Some(_) {
      bold = b.bold
    }
  }
  let has_extracted = size_px is Some(_) ||
    color_argb is Some(_) ||
    opacity is Some(_) ||
    bold is Some(_)
  let font : @v3.FontStyle? = if !has_extracted {
    base_font
  } else {
    match base_font {
      Some(f) =>
        Some({
          size_px: match size_px {
            Some(v) => Some(v)
            None => f.size_px
          },
          color_argb: match color_argb {
            Some(v) => Some(v)
            None => f.color_argb
          },
          opacity: match opacity {
            Some(v) => Some(v)
            None => f.opacity
          },
          bold: match bold {
            Some(v) => Some(v)
            None => f.bold
          },
          gradient: f.gradient,
        })
      None =>
        Some({
          size_px,
          color_argb,
          opacity,
          bold,
          gradient: None,
        })
    }
  }
  { placement: @v3.PLACEMENT_SCROLL_RTL, font }
}

///| 构造降级后的 Classification：保留 TAG_ADVANCED，补上 TAG_DOWNGRADED（去重保序）。
fn build_classification(existing : @v3.Classification?) -> @v3.Classification {
  let tags : Array[@v3.Tag] = match existing {
    Some(c) => c.tags.copy()
    None => []
  }
  if !tags.contains(@v3.Tag::TAG_ADVANCED) {
    tags.push(@v3.Tag::TAG_ADVANCED)
  }
  if !tags.contains(@v3.Tag::TAG_DOWNGRADED) {
    tags.push(@v3.Tag::TAG_DOWNGRADED)
  }
  { tags, }
}

priv enum RecordPlan {
  PassThrough
  Kept(String)
  Unsupported(String)
  BatchPending(String, Int, Bytes)
}

fn meta_platform(metas : Array[@v3.OriginMeta], o : @v3.OriginRecord) -> String {
  let idx = o.meta_index.reinterpret_as_int()
  if idx >= 0 && idx < metas.length() { metas[idx].platform } else { "" }
}

///| 对整批应用 native 降级（不修改输入），按平台分组批量调用 lookup 返回的批量降级函数。
pub fn downgrade_batch_grouped(
  batch : @v3.DanmakuBundle,
  config : @v3.NativeDowngradeConfig,
  lookup : (String) -> @adapter_api.NativeDowngradeBatchFn?,
) -> NativeDowngradeOutcome {
  let is_rich = config.target is @v3.NativeDowngradeTarget::NATIVE_DOWNGRADE_TARGET_RICH_TEXT
  let raw_fallback = config.on_unparseable is @v3.NativeDowngradeUnparseable::NATIVE_DOWNGRADE_UNPARSEABLE_RAW_TEXT
  let has_filter = config.apply_platforms.length() > 0
  let origins_by_rec = index_origins_by_record(batch)
  let metas = batch.origin_metas

  let n = batch.records.length()
  let plans : Array[RecordPlan] = Array(capacity=n)
  let fn_cache : Map[String, @adapter_api.NativeDowngradeBatchFn?] = Map([])
  let pending_inputs : Map[String, Array[@adapter_api.NativeDowngradeInput]] = Map([])
  let mut native_count : UInt = 0U

  // 第一遍：按平台分组收集全部待降级 native 载荷（每平台一次批量调用）。
  for r in batch.records {
    let data = match r.data {
      Some(d) => d
      None => {
        plans.push(RecordPlan::PassThrough)
        continue
      }
    }
    let payload = match data.content {
      Some(c) =>
        match c.body {
          @v3.DanmakuContent_Body::Native(b) => b
          _ => {
            plans.push(RecordPlan::PassThrough)
            continue
          }
        }
      None => {
        plans.push(RecordPlan::PassThrough)
        continue
      }
    }
    native_count += 1U
    let origins : Array[@v3.OriginRecord] = match origins_by_rec.get(r.id) {
      Some(v) => v
      None => []
    }
    let first_platform = if origins.length() > 0 { meta_platform(metas, origins[0]) } else { "" }

    let eligible_origins : Array[@v3.OriginRecord] = if !has_filter {
      origins
    } else {
      let filtered : Array[@v3.OriginRecord] = []
      for o in origins {
        if config.apply_platforms.contains(meta_platform(metas, o)) {
          filtered.push(o)
        }
      }
      filtered
    }
    if has_filter && eligible_origins.length() == 0 {
      plans.push(RecordPlan::Kept(first_platform))
      continue
    }

    let mut chosen_platform = ""
    let mut found_fn = false
    for o in eligible_origins {
      let p = meta_platform(metas, o)
      let f_opt = match fn_cache.get(p) {
        Some(cached) => cached
        None => {
          let loaded = lookup(p)
          fn_cache[p] = loaded
          loaded
        }
      }
      if f_opt is Some(_) {
        chosen_platform = p
        found_fn = true
        break
      }
    }
    if !found_fn {
      let plat = if eligible_origins.length() > 0 {
        meta_platform(metas, eligible_origins[0])
      } else {
        first_platform
      }
      plans.push(RecordPlan::Unsupported(plat))
      continue
    }

    let exts : Array[@v3.ExtensionPayload] = []
    for o in eligible_origins {
      if meta_platform(metas, o) == chosen_platform {
        for e in o.extensions {
          exts.push(e)
        }
      }
    }
    let list = match pending_inputs.get(chosen_platform) {
      Some(v) => v
      None => {
        let fresh : Array[@adapter_api.NativeDowngradeInput] = []
        pending_inputs[chosen_platform] = fresh
        fresh
      }
    }
    let idx = list.length()
    list.push({ payload, extensions: exts })
    plans.push(RecordPlan::BatchPending(chosen_platform, idx, payload))
  }

  // 每平台执行一次批量降级。
  let batch_results : Map[String, Array[@adapter_api.NativeDowngradeResult?]] = Map([])
  for platform, inputs in pending_inputs {
    match fn_cache.get(platform) {
      Some(Some(batch_fn)) => batch_results[platform] = batch_fn(inputs)
      _ => ()
    }
  }

  // 第二遍：按原记录顺序回填降级结果、重算摘要并清理丢弃记录的引用。
  let out_records : Array[@v3.DanmakuRecord] = Array(capacity=n)
  let entries : Array[@v3.NativeDowngradeEntry] = []
  let dropped : Map[String, Bool] = Map([])
  let mut downgraded_count : UInt = 0U
  let mut dropped_count : UInt = 0U
  let mut raw_text_count : UInt = 0U
  let mut unsupported_count : UInt = 0U
  let mut kept_count : UInt = 0U

  for i = 0; i < n; i = i + 1 {
    let r = batch.records[i]
    match plans[i] {
      RecordPlan::PassThrough => out_records.push(r)
      RecordPlan::Kept(platform) => {
        out_records.push(r)
        kept_count += 1U
        entries.push({
          record_id: r.id,
          platform,
          outcome: @v3.NativeDowngradeEntry_Outcome::KEPT,
        })
      }
      RecordPlan::Unsupported(platform) => {
        out_records.push(r)
        unsupported_count += 1U
        entries.push({
          record_id: r.id,
          platform,
          outcome: @v3.NativeDowngradeEntry_Outcome::UNSUPPORTED,
        })
      }
      RecordPlan::BatchPending(chosen_platform, idx, payload) => {
        let data = r.data.unwrap()
        let raw_res : @adapter_api.NativeDowngradeResult? = match batch_results.get(chosen_platform) {
          Some(arr) if idx < arr.length() => arr[idx]
          _ => None
        }
        let parsed_blocks : Array[@adapter_api.NativeDowngradeBlock]? = match raw_res {
          Some(res) => {
            let non_empty : Array[@adapter_api.NativeDowngradeBlock] = []
            for b in res.blocks {
              if !b.text.trim().is_empty() {
                non_empty.push(b)
              }
            }
            if non_empty.length() > 0 { Some(non_empty) } else { None }
          }
          None => None
        }
        match parsed_blocks {
          Some(blocks) => {
            let new_data : @v3.Danmaku = {
              ..data,
              classification: Some(build_classification(data.classification)),
              appearance: Some(build_appearance(data.appearance, blocks, is_rich)),
              content: Some({ body: build_body(blocks, is_rich) }),
            }
            let digest = @digest.semantic_digest(new_data)
            out_records.push({
              ..r,
              data: Some(new_data),
              content_digest: Some(digest),
            })
            downgraded_count += 1U
            entries.push({
              record_id: r.id,
              platform: chosen_platform,
              outcome: @v3.NativeDowngradeEntry_Outcome::DOWNGRADED,
            })
          }
          None =>
            if raw_fallback {
              match printable_utf8(payload) {
                Some(raw_text) => {
                  let raw_blocks : Array[@adapter_api.NativeDowngradeBlock] = [
                    {
                      text: raw_text,
                      size_px: None,
                      color_argb: None,
                      opacity: None,
                      bold: None,
                    },
                  ]
                  let new_data : @v3.Danmaku = {
                    ..data,
                    classification: Some(build_classification(data.classification)),
                    appearance: Some(
                      build_appearance(data.appearance, raw_blocks, is_rich),
                    ),
                    content: Some({ body: build_body(raw_blocks, is_rich) }),
                  }
                  let digest = @digest.semantic_digest(new_data)
                  out_records.push({
                    ..r,
                    data: Some(new_data),
                    content_digest: Some(digest),
                  })
                  raw_text_count += 1U
                  entries.push({
                    record_id: r.id,
                    platform: chosen_platform,
                    outcome: @v3.NativeDowngradeEntry_Outcome::RAW_TEXT,
                  })
                }
                None => {
                  dropped[r.id] = true
                  dropped_count += 1U
                  entries.push({
                    record_id: r.id,
                    platform: chosen_platform,
                    outcome: @v3.NativeDowngradeEntry_Outcome::DROPPED,
                  })
                }
              }
            } else {
              dropped[r.id] = true
              dropped_count += 1U
              entries.push({
                record_id: r.id,
                platform: chosen_platform,
                outcome: @v3.NativeDowngradeEntry_Outcome::DROPPED,
              })
            }
        }
      }
    }
  }

  let out_batch : @v3.DanmakuBundle = if dropped.length() == 0 {
    { ..batch, records: out_records }
  } else {
    let links : Array[@v3.OriginLink] = []
    let used_origins : Map[String, Bool] = Map([])
    let used_blob_hashes : Map[Bytes, Bool] = Map([])
    let mut has_locator_only = false
    for link in batch.origin_links {
      if !dropped.contains(link.record_id) {
        links.push(link)
        for att in link.origins {
          used_origins[att.origin_id] = true
          match att.raw {
            Some(r) if r.sha256.length() > 0 => used_blob_hashes[r.sha256] = true
            _ => has_locator_only = true
          }
        }
      }
    }
    let origins : Array[@v3.OriginRecord] = []
    for o in batch.origins {
      if used_origins.contains(o.id) {
        origins.push(o)
      }
    }
    let attachments : Array[@v3.BlobAttachment] = if links.length() == 0 {
      []
    } else if has_locator_only {
      batch.attachments
    } else {
      let kept_att : Array[@v3.BlobAttachment] = []
      for a in batch.attachments {
        if used_blob_hashes.contains(a.sha256) {
          kept_att.push(a)
        }
      }
      kept_att
    }
    let signals : Array[@v3.WeightSignal] = []
    for w in batch.weight_signals {
      if !dropped.contains(w.target_record_id) {
        signals.push(w)
      }
    }
    let relations : Array[@v3.DanmakuRelation] = []
    for rel in batch.relations {
      if !dropped.contains(rel.source_id) && !dropped.contains(rel.target_id) {
        relations.push(rel)
      }
    }
    let merge_groups : Array[@v3.MergeGroup] = []
    for g in batch.merge_groups {
      let members : Array[String] = []
      for m in g.member_ids {
        if !dropped.contains(m) {
          members.push(m)
        }
      }
      if !dropped.contains(g.merged_record_id) && members.length() > 0 {
        merge_groups.push({ ..g, member_ids: members })
      }
    }
    {
      ..batch,
      records: out_records,
      origins,
      origin_links: links,
      attachments,
      weight_signals: signals,
      relations,
      merge_groups,
    }
  }

  let report : @v3.NativeDowngradeReport = {
    entries,
    native_count,
    downgraded_count,
    dropped_count,
    raw_text_count,
    unsupported_count,
    kept_count,
  }
  { batch: out_batch, report }
}

///| 对整批应用 native 降级（接受单条 lookup）。
pub fn downgrade_batch(
  batch : @v3.DanmakuBundle,
  config : @v3.NativeDowngradeConfig,
  lookup : (String) -> @adapter_api.NativeDowngradeFn?,
) -> NativeDowngradeOutcome {
  downgrade_batch_grouped(batch, config, fn(p) {
    match lookup(p) {
      Some(f) => Some(@adapter_api.lift_single_downgrade(f))
      None => None
    }
  })
}

///| 使用 Registry 中注册的降级函数对整批执行降级。
pub fn downgrade_batch_with_registry(
  batch : @v3.DanmakuBundle,
  config : @v3.NativeDowngradeConfig,
  registry : @adapter_api.Registry,
) -> NativeDowngradeOutcome {
  downgrade_batch(batch, config, fn(p) { registry.get_native_downgrade(p) })
}

///| 构造错误响应。
fn error_response(
  status : @v3.PluginStatus,
  message : String,
) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error: message }
}

///| 解包 protobuf 字节 → 消息。
fn[T : @lib.Read] decode_message(bytes : Bytes) -> Result[T, Error] {
  try Ok(@lib.Read::read(@lib.BytesReader::from_bytes(bytes))) catch {
    e => Err(e)
  }
}

///| 消息 → protobuf 字节。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///| 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(NATIVE_DOWNGRADE_PLUGIN_ID, PLUGIN_VERSION, [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "apply",
      "dan_any.v3.DanmakuBundle",
      "dan_any.v3.NativeDowngradeConfig",
      "dan_any.v3.NativeDowngradeReport",
      true,
      false,
    ),
  ])
}

///| 统一插件入口（显式注入批量 lookup）。
pub fn run_plugin_with_batch_lookup(
  req : @v3.PluginRequest,
  lookup : (String) -> @adapter_api.NativeDowngradeBatchFn?,
) -> @v3.PluginResponse {
  if req.plugin_id != NATIVE_DOWNGRADE_PLUGIN_ID {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  if req.method_ != "apply" {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
      "unknown method: \{req.method_}",
    )
  }
  let batch_res : Result[@v3.DanmakuBundle, Error] = decode_message(req.payload)
  let batch = match batch_res {
    Ok(v) => v
    Err(_) =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
        "batch decode failed",
      )
  }
  let config : @v3.NativeDowngradeConfig = if req.config.length() == 0 {
    Default::default()
  } else {
    let r : Result[@v3.NativeDowngradeConfig, Error] = decode_message(req.config)
    match r {
      Ok(v) => v
      Err(_) =>
        return error_response(
          @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT,
          "config decode failed",
        )
    }
  }
  let outcome = downgrade_batch_grouped(batch, config, lookup)
  let batch_bytes = match encode_message(outcome.batch) {
    Some(v) => v
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "batch encode failed",
      )
  }
  let report_bytes = match encode_message(outcome.report) {
    Some(v) => v
    None =>
      return error_response(
        @v3.PluginStatus::PLUGIN_STATUS_INTERNAL,
        "report encode failed",
      )
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: batch_bytes,
    report: report_bytes,
  }
}

///| 统一插件入口（显式注入单条 lookup）。
pub fn run_plugin_with_lookup(
  req : @v3.PluginRequest,
  lookup : (String) -> @adapter_api.NativeDowngradeFn?,
) -> @v3.PluginResponse {
  run_plugin_with_batch_lookup(req, fn(p) {
    match lookup(p) {
      Some(f) => Some(@adapter_api.lift_single_downgrade(f))
      None => None
    }
  })
}

///| 统一插件入口（显式注入 Registry）。
pub fn run_plugin_with_registry(
  req : @v3.PluginRequest,
  registry : @adapter_api.Registry,
) -> @v3.PluginResponse {
  run_plugin_with_lookup(req, fn(p) { registry.get_native_downgrade(p) })
}

///| 统一插件入口（使用已通过 register_downgrade* 注入的表）。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  run_plugin_with_batch_lookup(req, fn(p) { injected_downgrades.val.get(p) })
}
