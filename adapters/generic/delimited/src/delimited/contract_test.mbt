///|
fn contract_delimited_bytes() -> Bytes {
  @utf8.encode("12.5,hello\n0,first\n3.25,with,comma\n")
}

///|
test "contract：generic delimited 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    contract_delimited_bytes(),
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
  @contract.assert_bundle_contract(batch)
}

///|
test "contract：generic delimited 原生往返" {
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = DelimitedTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    transformer,
    contract_delimited_bytes(),
  )
}

///|
test "contract：generic delimited 无官方 ID 往返稳定" {
  let adapter : &@adapter_api.DanmakuAdapter = DelimitedAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = DelimitedTransformer::new()
  @contract.assert_no_id_roundtrip_stable(
    adapter,
    transformer,
    contract_delimited_bytes(),
  )
}
