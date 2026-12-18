///|
test "contract：bili-pb-command 导入批次契约" {
  let adapter : &@adapter_api.DanmakuAdapter = @command.BiliPbCommandAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1700000000000L,
  )
  let batch = adapter.import_bytes(command_sample_bytes(), idp)
  @contract.assert_bundle_contract(batch)
}
