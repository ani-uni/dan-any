// 乐视视频 JSON 适配器边界测试：坏时间/空文本/未知字段/缺 id/lossy 载体。

///|
fn import_edge(text : String) -> @v3.DanmakuBundle raise {
  let a = LeshiJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), @identity.DeterministicRecordIdProvider::new(1700000000000L))
}

///|
fn try_import_edge(text : String) -> Result[@v3.DanmakuBundle, Error] {
  try {
    Ok(import_edge(text))
  } catch {
    e => Err(e)
  }
}

///|
fn loss_paths_edge(batch : @v3.DanmakuBundle) -> Array[String] {
  let out : Array[String] = []
  match batch.preservation {
    Some(p) =>
      for l in p.field_losses {
        out.push(l.field_path)
      }
    None => ()
  }
  out
}

test "边界：负时间/超界/空文本跳过，未知字段保留，缺 id 由 idp 生成" {
  let batch = import_edge(boundary_clean)
  // 5 条输入：负时间、超界、空文本跳过；未知字段与缺 id 两条合法
  assert_eq(batch.records.length(), 4)
  assert_eq(batch.origins.length(), 4)
  let paths = loss_paths_edge(batch)
  assert_true(paths.length() >= 9) // 1 skipped + 多条非法/边界字段
  assert_true(paths.iter().any(p => p.has_prefix("[0]")))
  assert_true(paths.iter().any(p => p.has_prefix("[1]")))
  assert_true(paths.iter().any(p => p == "[2]"))
  // 合法保留项：未知字段进 raw
  // 按顺序：负时间(0)/超界(1)/空文本跳过/未知字段(3)/缺 id(4)；未知字段在第 3 条
  let body = batch.records[2].data.unwrap().content.unwrap().body
  match body {
    @v3.DanmakuContent_Body::Text(s) => assert_eq(s, "未知位置")
    _ => fail("unexpected body")
  }
}

test "边界：lossy 载体整体拒绝" {
  match try_import_edge(boundary_lossy) {
    Err(@adapter_api.AdapterError::LossyReimportRejected(_)) => ()
    _ => fail("expect LossyReimportRejected")
  }
}

test "边界：非法 position/font/color 记 FieldLoss 并回退" {
  let batch = import_edge(boundary_clean)
  let paths = loss_paths_edge(batch)
  assert_true(paths.iter().any(p => p == "[3].position"))
  assert_true(paths.iter().any(p => p == "[3].font"))
  assert_true(paths.iter().any(p => p == "[3].color"))
  assert_true(paths.iter().any(p => p == "[3].addtime"))
  assert_true(paths.iter().any(p => p == "[4].color")) // 000000
  assert_true(paths.iter().any(p => p == "[4]")) // 缺 id
}
