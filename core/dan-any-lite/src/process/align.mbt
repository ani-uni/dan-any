fn align_items_of_records(
  records : Array[@model.LiteRecord],
) -> Array[@danalign.AlignItem] {
  let items : Array[@danalign.AlignItem] = []
  for r in records {
    items.push(@danalign.AlignItem::{
      position_ms: r.position_ms,
      text: r.text,
    })
  }
  items
}

pub(all) struct LiteAlignEstimate {
  batch_index : Int
  estimated_offset_ms : Int
  votes : Int
  match_count : Int
  match_ratio : Double
  effective_ratio : Double
  consensus_ratio : Double
  applied : Bool
}

pub(all) struct LiteCrossMatch {
  left_batch_index : Int
  left_record_index : Int
  left_id : String
  right_batch_index : Int
  right_record_index : Int
  right_id : String
  confidence : Double
}

fn shift_records_lite(
  batch : Array[@model.LiteRecord],
  estimated_offset_ms : Int,
) -> Array[@model.LiteRecord] {
  let raw = -(estimated_offset_ms.to_int64())
  let offset : Int64 = if raw < -2147483648L {
    -2147483648L
  } else if raw > 2147483647L {
    2147483647L
  } else {
    raw
  }
  let out : Array[@model.LiteRecord] = []
  for r in batch {
    let shifted = r.position_ms.to_int64() + offset
    let pos : UInt = if shifted < 0L {
      0U
    } else if shifted > 4294967295L {
      4294967295U
    } else {
      shifted.to_uint()
    }
    out.push(if pos != r.position_ms { { ..r, position_ms: pos } } else { r })
  }
  out
}

pub fn align_batches_lite(
  batches : Array[Array[@model.LiteRecord]],
  opts : LiteAlignOptions,
) -> (Array[Array[@model.LiteRecord]], Array[LiteAlignEstimate]) {
  let batch_count = batches.length()
  if batch_count == 0 {
    return ([], [])
  }
  let ref_index = if opts.reference_index < 0 {
    0
  } else if opts.reference_index >= batch_count {
    batch_count - 1
  } else {
    opts.reference_index
  }
  let params = @danalign.AlignParams::{
    min_match_ratio: opts.min_match_ratio,
    min_effective_ratio: opts.min_effective_ratio,
    min_consensus_ratio: opts.min_consensus_ratio,
    offset_threshold_ms: opts.offset_threshold_ms,
    bucket_ms: opts.bucket_ms,
  }
  let ref_items = align_items_of_records(batches[ref_index])
  let result : Array[Array[@model.LiteRecord]] = []
  let estimates : Array[LiteAlignEstimate] = []
  for bi in 0..<batch_count {
    let batch = batches[bi]
    if bi == ref_index {
      result.push(batch)
      estimates.push({
        batch_index: bi,
        estimated_offset_ms: 0,
        votes: 0,
        match_count: 0,
        match_ratio: 0.0,
        effective_ratio: 0.0,
        consensus_ratio: 0.0,
        applied: false,
      })
    } else {
      let estimate = @danalign.estimate_offset(
        ref_items,
        align_items_of_records(batch),
        params,
      )
      estimates.push({
        batch_index: bi,
        estimated_offset_ms: estimate.estimated_offset_ms,
        votes: estimate.votes,
        match_count: estimate.match_count,
        match_ratio: estimate.match_ratio,
        effective_ratio: estimate.effective_ratio,
        consensus_ratio: estimate.consensus_ratio,
        applied: estimate.should_apply,
      })
      result.push(
        if estimate.should_apply {
          shift_records_lite(batch, estimate.estimated_offset_ms)
        } else {
          batch
        },
      )
    }
  }
  (result, estimates)
}

fn write_align_double(buf : Buffer, v : Double) -> Unit {
  if v.is_nan() || v.is_inf() {
    buf.write_string_utf8("0.0")
  } else {
    buf.write_string_utf8(v.to_string())
  }
}

pub fn encode_align_estimates_json(
  estimates : Array[LiteAlignEstimate],
) -> String {
  let buf = Buffer(capacity=256)
  buf.write_byte(b'[')
  for i in 0..<estimates.length() {
    if i > 0 {
      buf.write_byte(b',')
    }
    let e = estimates[i]
    buf.write_string_utf8("{\"batch_index\":")
    write_report_int(buf, e.batch_index)
    buf.write_string_utf8(",\"estimated_offset_ms\":")
    write_report_int(buf, e.estimated_offset_ms)
    buf.write_string_utf8(",\"votes\":")
    write_report_int(buf, e.votes)
    buf.write_string_utf8(",\"match_count\":")
    write_report_int(buf, e.match_count)
    buf.write_string_utf8(",\"match_ratio\":")
    write_align_double(buf, e.match_ratio)
    buf.write_string_utf8(",\"effective_ratio\":")
    write_align_double(buf, e.effective_ratio)
    buf.write_string_utf8(",\"consensus_ratio\":")
    write_align_double(buf, e.consensus_ratio)
    buf.write_string_utf8(",\"applied\":")
    buf.write_string_utf8(if e.applied { "true" } else { "false" })
    buf.write_byte(b'}')
  }
  buf.write_byte(b']')
  let bytes = buf.to_bytes()
  @model.decode_utf8_lossy(bytes, 0, bytes.length())
}

fn time_gap_lite(a : UInt, b : UInt) -> UInt {
  if a > b { a - b } else { b - a }
}

pub fn curate_lite_json(
  batches : Array[Array[@model.LiteRecord]],
  opts : LiteAlignOptions,
  time_tolerance_ms : UInt,
  apply_alignment : Bool,
) -> (Array[Array[@model.LiteRecord]], String) {
  let (aligned, raw_estimates) = align_batches_lite(batches, opts)
  let (result_batches, estimates) = if apply_alignment {
    (aligned, raw_estimates)
  } else {
    (batches, raw_estimates.map(fn(e) { { ..e, applied: false } }))
  }
  let normalized : Array[Array[String]] = []
  let mut input_record_count = 0
  for batch in result_batches {
    input_record_count += batch.length()
    let norms : Array[String] = []
    for r in batch {
      norms.push(@danalign.normalize_align_text(r.text))
    }
    normalized.push(norms)
  }
  let matches : Array[LiteCrossMatch] = []
  for bi in 0..<result_batches.length() {
    for bj in (bi + 1)..<result_batches.length() {
      let left = result_batches[bi]
      let right = result_batches[bj]
      let left_norms = normalized[bi]
      let right_norms = normalized[bj]
      for li in 0..<left.length() {
        let lr = left[li]
        let lnorm = left_norms[li]
        for ri in 0..<right.length() {
          let rr = right[ri]
          let confidence : Double? = if lr.id.length() > 0 && lr.id == rr.id {
            Some(0.95)
          } else if lnorm.length() > 0 &&
            lnorm == right_norms[ri] &&
            time_gap_lite(lr.position_ms, rr.position_ms) <= time_tolerance_ms {
            Some(0.6)
          } else {
            None
          }
          match confidence {
            Some(c) =>
              matches.push({
                left_batch_index: bi,
                left_record_index: li,
                left_id: lr.id,
                right_batch_index: bj,
                right_record_index: ri,
                right_id: rr.id,
                confidence: c,
              })
            None => ()
          }
        }
      }
    }
  }
  let buf = Buffer(capacity=256)
  buf.write_string_utf8("{\"estimates\":")
  buf.write_string_utf8(encode_align_estimates_json(estimates))
  buf.write_string_utf8(",\"matches\":[")
  for i in 0..<matches.length() {
    if i > 0 {
      buf.write_byte(b',')
    }
    let m = matches[i]
    buf.write_string_utf8("{\"left_batch_index\":")
    write_report_int(buf, m.left_batch_index)
    buf.write_string_utf8(",\"left_record_index\":")
    write_report_int(buf, m.left_record_index)
    buf.write_string_utf8(",\"left_id\":")
    @model.write_json_escaped(buf, m.left_id)
    buf.write_string_utf8(",\"right_batch_index\":")
    write_report_int(buf, m.right_batch_index)
    buf.write_string_utf8(",\"right_record_index\":")
    write_report_int(buf, m.right_record_index)
    buf.write_string_utf8(",\"right_id\":")
    @model.write_json_escaped(buf, m.right_id)
    buf.write_string_utf8(",\"confidence\":")
    write_align_double(buf, m.confidence)
    buf.write_byte(b'}')
  }
  buf.write_string_utf8("],\"input_record_count\":")
  write_report_int(buf, input_record_count)
  buf.write_string_utf8(",\"matched_group_count\":")
  write_report_int(buf, matches.length())
  buf.write_byte(b'}')
  let bytes = buf.to_bytes()
  (result_batches, @model.decode_utf8_lossy(bytes, 0, bytes.length()))
}

/// Align all batches to the reference batch via @danalign.estimate_offset, then
/// merge and stable-sort records by position_ms.
pub fn align_and_merge_lite(
  batches : Array[Array[@model.LiteRecord]],
  opts : LiteAlignOptions,
) -> Array[@model.LiteRecord] {
  let batch_count = batches.length()
  if batch_count == 0 {
    return []
  }
  let ref_index = if opts.reference_index < 0 {
    0
  } else if opts.reference_index >= batch_count {
    batch_count - 1
  } else {
    opts.reference_index
  }
  let params = @danalign.AlignParams::{
    min_match_ratio: opts.min_match_ratio,
    min_effective_ratio: opts.min_effective_ratio,
    min_consensus_ratio: opts.min_consensus_ratio,
    offset_threshold_ms: opts.offset_threshold_ms,
    bucket_ms: opts.bucket_ms,
  }
  let ref_items = align_items_of_records(batches[ref_index])
  let merged : Array[@model.LiteRecord] = []
  for bi in 0..<batch_count {
    let batch = batches[bi]
    if bi == ref_index {
      for r in batch {
        merged.push(r)
      }
      continue
    }
    let target_items = align_items_of_records(batch)
    let est = @danalign.estimate_offset(ref_items, target_items, params)
    let shift : Int64 = if est.should_apply {
      -(est.estimated_offset_ms.to_int64())
    } else {
      0L
    }
    if shift == 0L {
      for r in batch {
        merged.push(r)
      }
    } else {
      for r in batch {
        let raw = r.position_ms.to_int64() + shift
        let pos : UInt = if raw < 0L {
          0U
        } else if raw > 4294967295L {
          4294967295U
        } else {
          raw.to_uint()
        }
        if pos != r.position_ms {
          merged.push({ ..r, position_ms: pos })
        } else {
          merged.push(r)
        }
      }
    }
  }
  let total = merged.length()
  let order : Array[Int] = Array::makei(total, fn(i) { i })
  order.sort_by(fn(a, b) {
    let pa = merged[a].position_ms
    let pb = merged[b].position_ms
    if pa < pb { -1 }
    else if pa > pb { 1 }
    else if a < b { -1 }
    else if a > b { 1 }
    else { 0 }
  })
  let out : Array[@model.LiteRecord] = []
  for idx in order {
    out.push(merged[idx])
  }
  out
}
