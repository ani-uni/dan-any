// Provenance API（计划 §9 P2）：来源追溯与保真查询。
// 约束（计划 §3.4/§6.5）：有损记录可查询；过滤/去重不物理删除 Origin/Raw。

///|
/// 记录级保真摘要是否表示"存在语义损失"（v2 DMAttr.Compatible 的查询等价物）
pub fn semantic_lossy(f : @v3.FidelitySummary) -> Bool {
  f.semantic_fidelity == @v3.FIDELITY_PARTIAL ||
  f.semantic_fidelity == @v3.FIDELITY_UNKNOWN
}

///| 查询批次中有语义损失的记录 id（计划 P2 验收：有损记录可查询）。

///|
/// 关联路径：OriginLink.record_id → OriginAttachment.origin_id → effective fidelity（OriginRecord 优先，回退 OriginMeta.default_fidelity）。
pub fn records_with_loss(
  origins : Array[@v3.OriginRecord],
  origin_links : Array[@v3.OriginLink],
  metas~ : Array[@v3.OriginMeta] = [],
) -> Array[String] {
  let lossy_ids : Map[String, Bool] = Map([])
  for o in origins {
    let eff = match o.fidelity {
      Some(_) as f => f
      None => {
        let idx = o.meta_index.reinterpret_as_int()
        if idx >= 0 && idx < metas.length() { metas[idx].default_fidelity } else { None }
      }
    }
    match eff {
      Some(f) => if semantic_lossy(f) { lossy_ids[o.id] = true }
      None => ()
    }
  }
  let result = []
  for link in origin_links {
    for att in link.origins {
      if lossy_ids.contains(att.origin_id) {
        // 去重（同一记录多来源只报一次）
        if !result.contains(link.record_id) {
          result.push(link.record_id)
        }
      }
    }
  }
  result
}

///|
/// 字节级保真是否完整（EXACT_BYTE）：用于判断"原始文件/记录可恢复"（计划 §11）
pub fn byte_exact(f : @v3.FidelitySummary) -> Bool {
  f.byte_fidelity == @v3.FIDELITY_EXACT_BYTE
}

///|
/// 批量报告汇总：字节保留与语义保真分开统计（计划 §5.5：不得合并为单一 fidelity）
#derive(Eq, Debug)
pub struct FidelityStats {
  total_records : Int32
  mut byte_exact : Int32
  mut semantic_lossy : Int32
}

///|
pub fn fidelity_stats(
  origins : Array[@v3.OriginRecord],
  metas~ : Array[@v3.OriginMeta] = [],
) -> FidelityStats {
  let stats = {
    total_records: origins.length(),
    byte_exact: 0,
    semantic_lossy: 0,
  }
  for o in origins {
    let eff = match o.fidelity {
      Some(_) as f => f
      None => {
        let idx = o.meta_index.reinterpret_as_int()
        if idx >= 0 && idx < metas.length() { metas[idx].default_fidelity } else { None }
      }
    }
    match eff {
      Some(f) => {
        if byte_exact(f) {
          stats.byte_exact += 1
        }
        if semantic_lossy(f) {
          stats.semantic_lossy += 1
        }
      }
      None => ()
    }
  }
  stats
}
