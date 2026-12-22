const CURATION_PLUGIN_ID : String = "dan_any.plugin.curation"

const CURATION_ALGO_ID : String = "dan_any.curation"

const CURATION_ALGO_VERSION : String = "1"

///| 两条记录是否同一来源身份（同一 batch 不算跨来源对）
fn same_batch(a : @v3.CurationSourceRef, b : @v3.CurationSourceRef) -> Bool {
  a.batch_id == b.batch_id
}

///| 精确来源匹配：同一 OriginRecord.id 或同平台 + 同 source_danmaku_id
fn exact_origin_match(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
) -> @v3.CrossSourceMatchKind? {
  if a.origin_id != "" && a.origin_id == b.origin_id {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN)
  }
  if a.source_danmaku_id != "" && a.platform != "" &&
    a.source_danmaku_id == b.source_danmaku_id && a.platform == b.platform {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN)
  }
  None
}

///| 媒体 + 原始弹幕 ID 匹配
fn media_danmaku_match(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
) -> @v3.CrossSourceMatchKind? {
  if a.media_id != "" && a.media_id == b.media_id &&
    a.source_danmaku_id != "" && a.source_danmaku_id == b.source_danmaku_id {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_MEDIA_DANMAKU)
  }
  None
}

///| 时间差（毫秒，UInt 饱和）
fn time_gap(a : UInt, b : UInt) -> UInt where {
  proof_require: 0U <= a && a <= 4294967295U && 0U <= b && b <= 4294967295U,
  proof_ensure: r => 0U <= r && r <= 4294967295U,
  proof_ensure: r => a + r == b || b + r == a,
} {
  if a > b { a - b } else { b - a }
}

///| digest + 时间容差匹配
fn digest_time_match(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
  tolerance_ms : UInt,
) -> @v3.CrossSourceMatchKind? {
  if a.content_digest.length() > 0 && a.content_digest == b.content_digest &&
    time_gap(a.position_ms, b.position_ms) <= tolerance_ms {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_DIGEST_TIME)
  }
  None
}

///| 文本 + 时间容差匹配
fn text_time_match(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
  tolerance_ms : UInt,
) -> @v3.CrossSourceMatchKind? {
  if a.content_text != "" && a.content_text == b.content_text &&
    time_gap(a.position_ms, b.position_ms) <= tolerance_ms {
    return Some(@v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_TEXT_TIME)
  }
  None
}

///| 选择两条记录的匹配类型（强证据优先）
pub fn match_kind(
  a : @v3.CurationSourceRef,
  b : @v3.CurationSourceRef,
  config : @v3.CrossSourceMatchConfig,
) -> @v3.CrossSourceMatchKind? {
  if same_batch(a, b) { return None }
  match exact_origin_match(a, b) {
    Some(k) => return Some(k)
    None => ()
  }
  match media_danmaku_match(a, b) {
    Some(k) => return Some(k)
    None => ()
  }
  if config.allow_digest_match {
    match digest_time_match(a, b, config.time_tolerance_ms) {
      Some(k) => return Some(k)
      None => ()
    }
  }
  if config.allow_text_match {
    match text_time_match(a, b, config.time_tolerance_ms) {
      Some(k) => return Some(k)
      None => ()
    }
  }
  None
}

///| 平移对齐（UInt32 饱和）
fn align_shift_ms(pos : Int64, offset : Int64) -> Int64 where {
  proof_require: 0L <= pos && pos <= 4294967295L &&
    -2147483648L <= offset && offset <= 2147483647L,
  proof_ensure: r => align_shift_ok(pos, offset, r),
} {
  let new_ms = pos + offset
  if new_ms < 0L {
    0L
  } else if new_ms > 4294967295L {
    4294967295L
  } else {
    new_ms
  }
}

///| 比例缩放对齐：展开 pos * (duration + offset) / duration 避免 Int64 乘法回绕（UInt32 饱和）
fn align_scale_ms(pos : Int64, duration : Int64, offset : Int64) -> Int64 where {
  proof_require: 0L <= pos && pos <= 4294967295L &&
    1L <= duration && duration <= 4294967295L &&
    -2147483648L <= offset && offset <= 2147483647L,
  proof_ensure: r => align_scale_ok(pos, duration, offset, r),
} {
  if duration + offset <= 0L {
    0L
  } else if offset >= 0L {
    let a = pos * offset
    let q = a / duration
    proof_assert 0L <= a && a <= 4294967295L * 2147483647L
    proof_assert 0L <= q && q <= a
    proof_assert q * duration <= a && a < (q + 1L) * duration
    let total = pos + q
    if total > 4294967295L {
      4294967295L
    } else {
      total
    }
  } else {
    let neg_o = -offset
    let a = pos * neg_o
    let q = a / duration
    let rem = a % duration
    proof_assert 1L <= neg_o && neg_o < duration
    proof_assert 0L <= a && a <= 4294967295L * 2147483648L
    proof_assert a == q * duration + rem && 0L <= rem && rem < duration
    if rem == 0L {
      pos - q
    } else {
      pos - q - 1L
    }
  }
}

///| 时间对齐计算：按规则返回调整后的 position_ms（UInt32 饱和）
pub fn align_position(
  record : @v3.CurationSourceRef,
  rule : @v3.TimelineAlignment,
) -> UInt {
  match rule.position_min_ms {
    Some(min) =>
      if record.position_ms < min {
        return record.position_ms
      }
    None => ()
  }
  match rule.position_max_ms {
    Some(max) =>
      if record.position_ms > max {
        return record.position_ms
      }
    None => ()
  }
  let new_ms =
    if rule.scale {
      let duration = match record.duration_ms {
        Some(d) if d > 0U => d.to_int64()
        _ => return record.position_ms
      }
      align_scale_ms(
        record.position_ms.to_int64(),
        duration,
        rule.offset_ms.to_int64(),
      )
    } else {
      align_shift_ms(record.position_ms.to_int64(), rule.offset_ms.to_int64())
    }
  new_ms.to_uint()
}

///| 执行 curation：产出匹配与调整建议报告。
pub fn curate(input : @v3.CurationInput) -> @v3.CurationReport {
  let reports : Array[@v3.CrossSourceMatch] = []
  let adjustments : Array[@v3.TimelineAdjustment] = []
  let config = match input.match_config {
    Some(c) => c
    None => @v3.CrossSourceMatchConfig::{
      enabled: true,
      time_tolerance_ms: 0U,
      allow_digest_match: false,
      allow_text_match: false,
    }
  }
  if config.enabled {
    for i in 0..<input.records.length() {
      for j in (i + 1)..<input.records.length() {
        match match_kind(input.records[i], input.records[j], config) {
          Some(kind) => {
            let confidence = match kind {
              @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_EXACT_ORIGIN => 1.0
              @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_MEDIA_DANMAKU => 0.95
              @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_DIGEST_TIME => 0.85
              @v3.CrossSourceMatchKind::CROSS_SOURCE_MATCH_TEXT_TIME => 0.6
              _ => 0.0
            }
            reports.push(@v3.CrossSourceMatch::CrossSourceMatch(
              input.records[i].batch_id,
              input.records[i].record_id,
              input.records[j].batch_id,
              input.records[j].record_id,
              kind,
              confidence,
            ))
          }
          None => ()
        }
      }
    }
  }
  for record in input.records {
    for rule in input.alignments {
      if rule.batch_id != "" && rule.batch_id != record.batch_id { continue }
      let adjusted = align_position(record, rule)
      if adjusted != record.position_ms {
        adjustments.push(@v3.TimelineAdjustment::TimelineAdjustment(
          record.batch_id,
          record.record_id,
          record.position_ms,
          adjusted,
          "\{record.batch_id}:\{rule.offset_ms}:\{rule.scale}",
        ))
      }
    }
  }
  let group_count = reports.length()
  @v3.CurationReport::CurationReport(
    reports,
    adjustments,
    input.records.length().reinterpret_as_uint(),
    group_count.reinterpret_as_uint(),
    CURATION_ALGO_ID,
    CURATION_ALGO_VERSION,
  )
}

///| 单条记录的文本（非文本/富文本返回空串）
fn batch_text_of(record : @v3.DanmakuRecord) -> String {
  match record.data {
    Some(data) =>
      match data.content {
        Some(content) =>
          match content.body {
            @v3.DanmakuContent_Body::Text(text) => text
            _ => ""
          }
        None => ""
      }
    None => ""
  }
}

///| 记录位置毫秒（缺失视为 0）
fn batch_position_of(record : @v3.DanmakuRecord) -> UInt {
  match record.data {
    Some(data) =>
      match data.time {
        Some(time) => time.position_ms
        None => 0U
      }
    None => 0U
  }
}

///| 记录时长（缺失为 None）
fn batch_duration_of(record : @v3.DanmakuRecord) -> UInt? {
  match record.data {
    Some(data) =>
      match data.time {
        Some(time) => time.duration_ms
        None => None
      }
    None => None
  }
}

///| 记录内容摘要字节（缺失为空）
fn batch_digest_bytes_of(record : @v3.DanmakuRecord) -> Bytes {
  match record.content_digest {
    Some(digest) => digest.value
    None => Bytes::from_array([])
  }
}

///| 从批次记录与来源关联提取 CurationSourceRef 列表
fn source_refs_of_bundle(
  bundle : @v3.DanmakuBundle,
  batch_id : String,
) -> Array[@v3.CurationSourceRef] {
  let origin_by_id : Map[String, @v3.OriginRecord] = Map([])
  for origin in bundle.origins {
    origin_by_id[origin.id] = origin
  }
  let first_attachment : Map[String, @v3.OriginAttachment] = Map([])
  for link in bundle.origin_links {
    if link.origins.length() > 0 && !first_attachment.contains(link.record_id) {
      first_attachment[link.record_id] = link.origins[0]
    }
  }
  let refs : Array[@v3.CurationSourceRef] = []
  for record in bundle.records {
    let mut origin_id = ""
    let mut platform = ""
    let mut format = ""
    let mut source_danmaku_id = ""
    let mut source_author_id = ""
    let mut media_id = ""
    match first_attachment.get(record.id) {
      Some(attachment) => {
        origin_id = attachment.origin_id
        match origin_by_id.get(origin_id) {
          Some(origin) => {
            match origin.source_danmaku {
              Some(identifier) => source_danmaku_id = identifier.id
              None => ()
            }
            match origin.source_author {
              Some(identifier) => source_author_id = identifier.id
              None => ()
            }
            let meta_index = origin.meta_index.reinterpret_as_int()
            if meta_index >= 0 && meta_index < bundle.origin_metas.length() {
              let meta = bundle.origin_metas[meta_index]
              platform = meta.platform
              format = meta.format
              match meta.source_media {
                Some(media) => media_id = media.media_id
                None => ()
              }
            }
          }
          None => ()
        }
      }
      None => ()
    }
    refs.push(@v3.CurationSourceRef::{
      batch_id: batch_id,
      record_id: record.id,
      origin_id: origin_id,
      platform: platform,
      format: format,
      source_danmaku_id: source_danmaku_id,
      source_author_id: source_author_id,
      media_id: media_id,
      position_ms: batch_position_of(record),
      duration_ms: batch_duration_of(record),
      content_digest: batch_digest_bytes_of(record),
      content_text: batch_text_of(record),
    })
  }
  refs
}

///| 批次文本记录 → 自动对齐输入项
fn align_items_of_bundle(bundle : @v3.DanmakuBundle) -> Array[@danalign.AlignItem] {
  let items : Array[@danalign.AlignItem] = []
  for record in bundle.records {
    items.push(@danalign.AlignItem::{
      position_ms: batch_position_of(record),
      text: batch_text_of(record),
    })
  }
  items
}

///| 自动对齐配置 → 对齐参数（缺省取 AlignParams::default）
fn align_params_of(config : @v3.AutoAlignConfig) -> @danalign.AlignParams {
  let defaults = @danalign.AlignParams::default()
  let offset_threshold_ms = match config.offset_threshold_ms {
    Some(value) => value.reinterpret_as_int()
    None => defaults.offset_threshold_ms
  }
  let bucket_ms = match config.bucket_ms {
    Some(value) => value.reinterpret_as_int()
    None => defaults.bucket_ms
  }
  @danalign.AlignParams::{
    min_match_ratio: config.min_match_ratio.unwrap_or(defaults.min_match_ratio),
    min_effective_ratio: config.min_effective_ratio.unwrap_or(defaults.min_effective_ratio),
    min_consensus_ratio: config.min_consensus_ratio.unwrap_or(defaults.min_consensus_ratio),
    offset_threshold_ms: offset_threshold_ms,
    bucket_ms: bucket_ms,
  }
}

///| 平移整个批次并重算记录摘要（不修改原记录）
fn shifted_bundle(
  bundle : @v3.DanmakuBundle,
  estimated_offset_ms : Int,
) -> @v3.DanmakuBundle {
  let raw_offset = -estimated_offset_ms.to_int64()
  let records : Array[@v3.DanmakuRecord] = []
  for record in bundle.records {
    match record.data {
      Some(data) => {
        let position = match data.time {
          Some(time) => time.position_ms
          None => 0U
        }
        let shifted = if raw_offset < -2147483648L {
          align_shift_ms(position.to_int64(), -2147483648L)
        } else if raw_offset > 2147483647L {
          align_shift_ms(position.to_int64(), 2147483647L)
        } else {
          align_shift_ms(position.to_int64(), raw_offset)
        }
        let new_time : @v3.DanmakuTime? = match data.time {
          Some(time) => Some({ ..time, position_ms: shifted.to_uint() })
          None =>
            Some(@v3.DanmakuTime::{
              position_ms: shifted.to_uint(),
              duration_ms: None,
            })
        }
        let new_data : @v3.Danmaku = { ..data, time: new_time }
        let digest = @digest.semantic_digest(new_data)
        let new_record : @v3.DanmakuRecord = {
          ..record,
          data: Some(new_data),
          content_digest: Some(digest),
        }
        records.push(new_record)
      }
      None => records.push(record)
    }
  }
  { ..bundle, records: records }
}

///| 批次标识：batch_ids[i] 或回退 batch-{i}
fn batch_id_of(input : @v3.CurationBatchesInput, index : Int) -> String {
  if index >= 0 && index < input.batch_ids.length() && input.batch_ids[index] != "" {
    input.batch_ids[index]
  } else {
    "batch-\{index}"
  }
}

///| 空批次报告
fn empty_batches_report() -> @v3.CurationBatchesReport {
  @v3.CurationBatchesReport::{
    estimates: [],
    aligned_bundles: [],
    curation_report: None,
    algorithm_id: CURATION_ALGO_ID,
    algorithm_version: CURATION_ALGO_VERSION,
  }
}

///| 解码批次并按配置执行自动对齐（返回报告、有效批次与批次标识）
fn build_aligned(
  input : @v3.CurationBatchesInput,
) -> Result[
  (@v3.CurationBatchesReport, Array[@v3.DanmakuBundle], Array[String]),
  String,
] {
  if input.bundles.length() == 0 {
    return Ok((empty_batches_report(), [], []))
  }
  let originals : Array[@v3.DanmakuBundle] = []
  for i in 0..<input.bundles.length() {
    let decoded : Result[@v3.DanmakuBundle, Error] = decode_message(input.bundles[i])
    match decoded {
      Ok(bundle) => originals.push(bundle)
      Err(_) => return Err("bundle decode failed at index \{i}")
    }
  }
  let batch_ids : Array[String] = []
  for i in 0..<input.bundles.length() {
    batch_ids.push(batch_id_of(input, i))
  }
  match input.auto_align {
    None => {
      let aligned : Array[Bytes] = []
      for bytes in input.bundles {
        aligned.push(bytes)
      }
      let report = @v3.CurationBatchesReport::{
        estimates: [],
        aligned_bundles: aligned,
        curation_report: None,
        algorithm_id: CURATION_ALGO_ID,
        algorithm_version: CURATION_ALGO_VERSION,
      }
      Ok((report, originals, batch_ids))
    }
    Some(config) => {
      let ref_index = config.reference_batch_index.reinterpret_as_int()
      if ref_index < 0 || ref_index >= originals.length() {
        return Err("reference_batch_index out of range")
      }
      let params = align_params_of(config)
      let ref_items = align_items_of_bundle(originals[ref_index])
      let estimates : Array[@v3.AutoAlignEstimate] = []
      let aligned_bundles : Array[Bytes] = []
      let effective_bundles : Array[@v3.DanmakuBundle] = []
      for i in 0..<originals.length() {
        let batch_index = i.reinterpret_as_uint()
        let batch_id = batch_ids[i]
        if i == ref_index {
          estimates.push(@v3.AutoAlignEstimate::{
            batch_index: batch_index,
            batch_id: batch_id,
            estimated_offset_ms: 0,
            votes: 0U,
            match_count: 0U,
            match_ratio: 0.0,
            effective_ratio: 0.0,
            consensus_ratio: 0.0,
            applied: false,
          })
          aligned_bundles.push(input.bundles[i])
          effective_bundles.push(originals[i])
        } else {
          let target_items = align_items_of_bundle(originals[i])
          let estimate = @danalign.estimate_offset(ref_items, target_items, params)
          let applied = estimate.should_apply && config.apply_alignment
          estimates.push(@v3.AutoAlignEstimate::{
            batch_index: batch_index,
            batch_id: batch_id,
            estimated_offset_ms: estimate.estimated_offset_ms,
            votes: estimate.votes.reinterpret_as_uint(),
            match_count: estimate.match_count.reinterpret_as_uint(),
            match_ratio: estimate.match_ratio,
            effective_ratio: estimate.effective_ratio,
            consensus_ratio: estimate.consensus_ratio,
            applied: applied,
          })
          if applied {
            let shifted = shifted_bundle(originals[i], estimate.estimated_offset_ms)
            match encode_message(shifted) {
              Some(bytes) => {
                aligned_bundles.push(bytes)
                effective_bundles.push(shifted)
              }
              None => return Err("aligned bundle encode failed at index \{i}")
            }
          } else {
            aligned_bundles.push(input.bundles[i])
            effective_bundles.push(originals[i])
          }
        }
      }
      let report = @v3.CurationBatchesReport::{
        estimates: estimates,
        aligned_bundles: aligned_bundles,
        curation_report: None,
        algorithm_id: CURATION_ALGO_ID,
        algorithm_version: CURATION_ALGO_VERSION,
      }
      Ok((report, effective_bundles, batch_ids))
    }
  }
}

///| 自动对齐多个批次，产出偏移估计与对齐后的批次字节
pub fn auto_align(
  input : @v3.CurationBatchesInput,
) -> Result[@v3.CurationBatchesReport, String] {
  match build_aligned(input) {
    Ok(outcome) => Ok(outcome.0)
    Err(message) => Err(message)
  }
}

///| 自动对齐（可选）后按需执行跨来源 curation
pub fn curate_batches(
  input : @v3.CurationBatchesInput,
) -> Result[@v3.CurationBatchesReport, String] {
  if input.bundles.length() == 0 {
    return Ok(empty_batches_report())
  }
  let (report, effective_bundles, batch_ids) = match build_aligned(input) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  match input.match_config {
    Some(config) => {
      if config.enabled {
        let records : Array[@v3.CurationSourceRef] = []
        for i in 0..<effective_bundles.length() {
          let refs = source_refs_of_bundle(
            effective_bundles[i],
            batch_ids[i],
          )
          for record in refs {
            records.push(record)
          }
        }
        let curation_input : @v3.CurationInput = {
          records: records,
          match_config: Some(config),
          alignments: [],
        }
        let curation_report = curate(curation_input)
        Ok({ ..report, curation_report: Some(curation_report) })
      } else {
        Ok(report)
      }
    }
    None => Ok(report)
  }
}

///| 构造错误响应（其余字段用默认值）。
fn error_response(status : @v3.PluginStatus, message : String) -> @v3.PluginResponse {
  @v3.PluginResponse::{ ..Default::default(), status, error: message }
}

///| 解包 protobuf 字节 → 消息（解码错误包装成 Result）。
fn[T : @lib.Read] decode_message(bytes : Bytes) -> Result[T, Error] {
  try Ok(@lib.Read::read(@lib.BytesReader::from_bytes(bytes))) catch { e => Err(e) }
}

///| 消息 → protobuf 字节（编码失败返回 None）。
fn[T : @lib.Write] encode_message(msg : T) -> Bytes? {
  let buf : @buffer.Buffer = Buffer()
  let r : Result[Unit, Error] = try Ok(msg.write(buf)) catch { e => Err(e) }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///| 追加 length-delimited 字段
fn append_delimited_field(
  buf : @buffer.Buffer,
  tag : UInt64,
  payload : Bytes,
) -> Result[Unit, Error] {
  try {
    buf |> @lib.write_varint(tag)
    buf |> @lib.write_bytes(payload)
    Ok(())
  } catch {
    e => Err(e)
  }
}

///| 追加字符串字段
fn append_string_field(
  buf : @buffer.Buffer,
  tag : UInt64,
  value : String,
) -> Result[Unit, Error] {
  try {
    buf |> @lib.write_varint(tag)
    buf |> @lib.write_string(value)
    Ok(())
  } catch {
    e => Err(e)
  }
}

///| 单个 AutoAlignEstimate 的字段编码（sint32 的嵌入长度按 zigzag 实际长度写入）
fn encode_align_estimate(
  estimate : @v3.AutoAlignEstimate,
) -> Result[Bytes, Error] {
  let buf : @buffer.Buffer = Buffer()
  try {
    if estimate.batch_index != 0U {
      buf |> @lib.write_varint(8UL)
      buf |> @lib.write_uint32(estimate.batch_index)
    }
    if estimate.batch_id != "" {
      buf |> @lib.write_varint(18UL)
      buf |> @lib.write_string(estimate.batch_id)
    }
    if estimate.estimated_offset_ms != 0 {
      buf |> @lib.write_varint(24UL)
      buf |> @lib.write_sint32(estimate.estimated_offset_ms)
    }
    if estimate.votes != 0U {
      buf |> @lib.write_varint(32UL)
      buf |> @lib.write_uint32(estimate.votes)
    }
    if estimate.match_count != 0U {
      buf |> @lib.write_varint(40UL)
      buf |> @lib.write_uint32(estimate.match_count)
    }
    if estimate.match_ratio != 0.0 {
      buf |> @lib.write_varint(49UL)
      buf |> @lib.write_double(estimate.match_ratio)
    }
    if estimate.effective_ratio != 0.0 {
      buf |> @lib.write_varint(57UL)
      buf |> @lib.write_double(estimate.effective_ratio)
    }
    if estimate.consensus_ratio != 0.0 {
      buf |> @lib.write_varint(65UL)
      buf |> @lib.write_double(estimate.consensus_ratio)
    }
    if estimate.applied {
      buf |> @lib.write_varint(72UL)
      buf |> @lib.write_bool(estimate.applied)
    }
    Ok(buf.to_bytes())
  } catch {
    e => Err(e)
  }
}

///| 编码 CurationBatchesReport（嵌套 estimate 手工控长以匹配生成读取器）
fn encode_batches_report_result(
  report : @v3.CurationBatchesReport,
) -> Result[Bytes, Error] {
  let buf : @buffer.Buffer = Buffer()
  for estimate in report.estimates {
    let payload = match encode_align_estimate(estimate) {
      Ok(value) => value
      Err(e) => return Err(e)
    }
    match append_delimited_field(buf, 10UL, payload) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  for bundle in report.aligned_bundles {
    match append_delimited_field(buf, 18UL, bundle) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  match report.curation_report {
    Some(curation_report) => {
      let inner_buf : @buffer.Buffer = Buffer()
      let written : Result[Unit, Error] = try {
        curation_report.write(inner_buf)
        Ok(())
      } catch {
        e => Err(e)
      }
      match written {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      match append_delimited_field(buf, 26UL, inner_buf.to_bytes()) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    None => ()
  }
  if report.algorithm_id != "" {
    match append_string_field(buf, 34UL, report.algorithm_id) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  if report.algorithm_version != "" {
    match append_string_field(buf, 42UL, report.algorithm_version) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  Ok(buf.to_bytes())
}

///| 编码 CurationBatchesReport（编码失败返回 None）
fn encode_batches_report(report : @v3.CurationBatchesReport) -> Bytes? {
  match encode_batches_report_result(report) {
    Ok(bytes) => Some(bytes)
    Err(_) => None
  }
}

///| 插件能力声明。
pub fn plugin_manifest() -> @v3.PluginManifest {
  @v3.PluginManifest::PluginManifest(CURATION_PLUGIN_ID, "0.1.0", [
    @v3.PluginMethodSpec::PluginMethodSpec(
      "curate",
      "dan_any.v3.CurationInput",
      "",
      "dan_any.v3.CurationReport",
      false,
      false,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "auto_align",
      "dan_any.v3.CurationBatchesInput",
      "",
      "dan_any.v3.CurationBatchesReport",
      false,
      false,
    ),
    @v3.PluginMethodSpec::PluginMethodSpec(
      "curate_batches",
      "dan_any.v3.CurationBatchesInput",
      "",
      "dan_any.v3.CurationBatchesReport",
      false,
      false,
    ),
  ])
}

///| 统一插件入口：method="curate" / "auto_align" / "curate_batches"。
pub fn run_plugin(req : @v3.PluginRequest) -> @v3.PluginResponse {
  if req.plugin_id != CURATION_PLUGIN_ID {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
  }
  if req.method_ == "curate" {
    let input_res : Result[@v3.CurationInput, Error] = decode_message(req.payload)
    let input = match input_res {
      Ok(v) => v
      Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "input decode failed")
    }
    let report = curate(input)
    let bytes = match encode_message(report) {
      Some(v) => v
      None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
    }
    return @v3.PluginResponse::{
      ..Default::default(),
      status: @v3.PluginStatus::PLUGIN_STATUS_OK,
      report: bytes,
    }
  }
  if req.method_ != "auto_align" && req.method_ != "curate_batches" {
    return error_response(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD,
      "unknown method: \{req.method_}",
    )
  }
  let input_res : Result[@v3.CurationBatchesInput, Error] = decode_message(req.payload)
  let input = match input_res {
    Ok(v) => v
    Err(_) => return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "input decode failed")
  }
  let result = if req.method_ == "auto_align" {
    auto_align(input)
  } else {
    curate_batches(input)
  }
  let report = match result {
    Ok(v) => v
    Err(message) =>
      return error_response(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, message)
  }
  let bytes = match encode_batches_report(report) {
    Some(v) => v
    None => return error_response(@v3.PluginStatus::PLUGIN_STATUS_INTERNAL, "report encode failed")
  }
  @v3.PluginResponse::{
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    report: bytes,
  }
}
