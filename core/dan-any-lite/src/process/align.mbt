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
