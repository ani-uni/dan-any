// 关系模型（计划 §6.5）：关系是标注，不物理删除记录。
// 支持添加、查询、撤销；不变量见 validate_relation。

///|
/// 构造关系（算法标识必填，置信度/创建时间可选）
pub fn make_relation(
  source_id : String,
  target_id : String,
  kind : @v3.RelationKind,
  algorithm_id : String,
  algorithm_version : String,
  confidence : Double?,
  created_at_ms : UInt64?,
) -> @v3.DanmakuRelation {
  {
    source_id,
    target_id,
    kind,
    algorithm_id: Some(algorithm_id),
    algorithm_version: Some(algorithm_version),
    confidence,
    created_at_ms,
  }
}

///|
/// 关系校验：返回问题列表（空 = 通过）
pub fn validate_relation(rel : @v3.DanmakuRelation) -> Array[String] {
  let issues = []
  if rel.source_id.is_empty() {
    issues.push("source_id 为空")
  }
  if rel.target_id.is_empty() {
    issues.push("target_id 为空")
  }
  if !rel.source_id.is_empty() && rel.source_id == rel.target_id {
    issues.push("source 与 target 相同")
  }
  if rel.kind == @v3.RELATION_UNSPECIFIED {
    issues.push("kind 未指定")
  }
  match rel.confidence {
    Some(c) =>
      if c < 0.0 || c > 1.0 {
        issues.push("confidence 越界（应在 0..1）")
      }
    None => ()
  }
  issues
}

///|
pub fn is_valid_relation(rel : @v3.DanmakuRelation) -> Bool {
  validate_relation(rel).length() == 0
}

///|
/// 是否存在同 (source, target, kind) 的关系
pub fn has_relation(
  relations : Array[@v3.DanmakuRelation],
  source_id : String,
  target_id : String,
  kind : @v3.RelationKind,
) -> Bool {
  for r in relations {
    if r.source_id == source_id && r.target_id == target_id && r.kind == kind {
      return true
    }
  }
  false
}

///| 添加关系。非法或重复返回 false；成功返回 true。

///|
/// 重复判定为同 (source, target, kind)——算法不同也不重复添加（标注以先到者为准）。
pub fn add_relation(
  relations : Array[@v3.DanmakuRelation],
  rel : @v3.DanmakuRelation,
) -> Bool {
  if !is_valid_relation(rel) {
    return false
  }
  if has_relation(relations, rel.source_id, rel.target_id, rel.kind) {
    return false
  }
  relations.push(rel)
  true
}

///|
/// 撤销关系（同 source/target/kind 的第一条）；返回是否撤销成功
pub fn remove_relation(
  relations : Array[@v3.DanmakuRelation],
  source_id : String,
  target_id : String,
  kind : @v3.RelationKind,
) -> Bool {
  let mut i = 0
  while i < relations.length() {
    let r = relations[i]
    if r.source_id == source_id && r.target_id == target_id && r.kind == kind {
      relations.remove(i) |> ignore
      return true
    }
    i += 1
  }
  false
}

///|
/// 查询与某记录相关的关系（source 或 target 命中）
pub fn relations_of(
  relations : Array[@v3.DanmakuRelation],
  record_id : String,
) -> Array[@v3.DanmakuRelation] {
  let out = []
  for r in relations {
    if r.source_id == record_id || r.target_id == record_id {
      out.push(r)
    }
  }
  out
}
