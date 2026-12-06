///|
/// 分片导出会话与单次导出必须逐字节一致（任意 budget 边界都不改变产物）。
test "分片导出会话：budget 1 / 7 / 1000 与单次导出逐字节一致" {
  let json = "{\"code\":0,\"data\":[[1.5,0,16777215,\"author\",\"hello\"],[2.25,1,16777215,\"\",\"top\"],[3,2,255,\"b\",\"bottom\"]]}"
  let adapter : &@adapter_api.DanmakuAdapter = @json.DplayerJsonAdapter::with_media_id(
    "player-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(json), idp)
  let one_shot = @adapter_api.DanmakuTransformer::export_bytes(
    @json.DplayerJsonTransformer::new(),
    batch,
  )
  for budget in [1, 7, 1000] {
    let session = @json.DplayerJsonExportSession::new(
      @json.DplayerJsonTransformer::new(),
      batch,
    )
    let mut out : Bytes = Bytes::make(0, b'\x00')
    let mut steps = 0
    while steps < 100 {
      steps += 1
      match session.step(budget) {
        @adapter_api.ExportStep::Running(processed, total) => {
          assert_true(processed <= total)
          assert_true(processed < total)
        }
        @adapter_api.ExportStep::Done(bytes) => {
          out = bytes
          break
        }
      }
    }
    assert_eq(out, one_shot)
  }
}
