// 来源合并回归测试：merge_fidelity 保真保守合并与 merge_origin_group 集合/保序约束。

///|
fn om_origin(
  id : String,
  meta_index : UInt,
  fidelity : @v3.FidelitySummary?,
  extensions : Array[@v3.ExtensionPayload],
  platform_id? : String = "",
) -> @v3.OriginRecord {
  {
    id,
    meta_index,
    source_danmaku: None,
    source_author: None,
    fidelity,
    imported_at_ms: None,
    extensions,
    platform_id,
  }
}

///|
fn om_meta(
  adapter_id : String,
  default_fidelity? : @v3.FidelitySummary? = None,
) -> @v3.OriginMeta {
  {
    platform: "bili",
    format: "test",
    source_media: None,
    adapter_id,
    adapter_version: "1",
    default_fidelity,
    extensions: [],
  }
}

///|
fn om_ext(payload_type : String, data : Bytes) -> @v3.ExtensionPayload {
  { payload_type, data }
}

///|
test "merge_fidelity：字节取最佳、语义取最差、UNSPECIFIED 不参与" {
  let metas = [om_meta("dan_any.adapter.a")]
  let f_unspec : @v3.FidelitySummary = {
    byte_fidelity: @v3.FIDELITY_UNSPECIFIED,
    semantic_fidelity: @v3.FIDELITY_UNSPECIFIED,
    note: None,
  }
  let f_partial : @v3.FidelitySummary = {
    byte_fidelity: @v3.FIDELITY_PARTIAL,
    semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
    note: Some("n1"),
  }
  let f_best_byte_worst_sem : @v3.FidelitySummary = {
    byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
    semantic_fidelity: @v3.FIDELITY_UNKNOWN,
    note: Some("n2"),
  }
  let o1 = om_origin("o1", 0U, Some(f_unspec), [])
  let o2 = om_origin("o1", 0U, Some(f_partial), [])
  let o3 = om_origin("o1", 0U, Some(f_best_byte_worst_sem), [])
  let m123 = merge_fidelity([o1, o2, o3], metas).unwrap()
  let m321 = merge_fidelity([o3, o2, o1], metas).unwrap()
  let m213 = merge_fidelity([o2, o1, o3], metas).unwrap()
  for m in [m123, m321, m213] {
    assert_eq(m.byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
    assert_eq(m.semantic_fidelity, @v3.FIDELITY_UNKNOWN)
  }
  assert_eq(m123.note, Some("n1; n2"))
}

///|
test "merge_fidelity：全 UNSPECIFIED 维持 UNSPECIFIED；全 None 返回 None" {
  let metas = [om_meta("dan_any.adapter.a")]
  let o_none = om_origin("o1", 0U, None, [])
  assert_true(merge_fidelity([o_none], metas) is None)
  let o_unspec = om_origin(
    "o1",
    0U,
    Some({
      byte_fidelity: @v3.FIDELITY_UNSPECIFIED,
      semantic_fidelity: @v3.FIDELITY_UNSPECIFIED,
      note: None,
    }),
    [],
  )
  let merged = merge_fidelity([o_unspec, o_unspec], metas).unwrap()
  assert_eq(merged.byte_fidelity, @v3.FIDELITY_UNSPECIFIED)
  assert_eq(merged.semantic_fidelity, @v3.FIDELITY_UNSPECIFIED)
  assert_true(merged.note is None)
}

///|
test "merge_origin_group：扩展集合并集保序、去重 note、多 adapter 备注、platform_id 回填" {
  let default_fid : @v3.FidelitySummary = {
    byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
    semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
    note: None,
  }
  let metas = [
    om_meta("dan_any.adapter.a", default_fidelity=Some(default_fid)),
    om_meta("dan_any.adapter.b"),
  ]
  let e1 = om_ext("ext.a", b"1")
  let e2 = om_ext("ext.b", b"2")
  let e3 = om_ext("ext.c", b"3")
  let g1 = om_origin("o1", 0U, None, [e1, e2], platform_id="")
  let g2 = om_origin(
    "o1",
    1U,
    Some({
      byte_fidelity: @v3.FIDELITY_PARTIAL,
      semantic_fidelity: @v3.FIDELITY_PARTIAL,
      note: Some("loss-note"),
    }),
    [e2, e3, e1],
    platform_id="pid-1",
  )
  let merged = merge_origin_group([g1, g2], metas)
  assert_eq(merged.meta_index, 0U)
  assert_eq(merged.platform_id, "pid-1")
  assert_eq(merged.extensions, [e1, e2, e3])
  let fid = merged.fidelity.unwrap()
  assert_eq(fid.byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  assert_eq(fid.semantic_fidelity, @v3.FIDELITY_PARTIAL)
  assert_eq(
    fid.note,
    Some("loss-note; merged adapters: dan_any.adapter.a, dan_any.adapter.b"),
  )
  // 与 base 默认保真一致时折叠为 None
  let same_group = merge_origin_group([g1, g1], metas)
  assert_true(same_group.fidelity is None)
}
