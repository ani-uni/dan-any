///|
test "contract：bili-json-up 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = @up.BiliJsonUpAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1700000000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(up_sample()), idp)
  @contract.assert_bundle_contract(batch)
}
