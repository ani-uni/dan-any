// 分片合并测试：不同 budget 的输出与同步 merge 逐字节一致；冲突错误带 record id。

fn encode_batch(batch : @v3.DanmakuBundle) -> Bytes {
  let buf : Buffer = Buffer()
  try batch.write(buf) catch {
    _ => abort("编码失败")
  }
  buf.to_bytes()
}

fn same_bytes(a : Bytes, b : Bytes) -> Bool {
  if a.length() != b.length() {
    return false
  }
  let mut i = 0
  while i < a.length() {
    if a[i] != b[i] {
      return false
    }
    i += 1
  }
  true
}

fn drain(run : MergeRun, budget : Int) -> MergeStep {
  let mut result = run.step(budget)
  let mut done = false
  while !done {
    match result {
      Running => result = run.step(budget)
      _ => done = true
    }
  }
  result
}

fn sync_bytes(batches : Array[@v3.DanmakuBundle]) -> Bytes {
  let r : Result[(@v3.DanmakuBundle, MergeReport), MergeError] = try Ok(
    merge_import_batches(batches),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(v) => encode_batch(v.0)
    Err(_) => abort("同步合并失败")
  }
}

///|
test "merge run：不同 budget 与同步合并输出一致" {
  let batches = [
    mk_batch([rec("1"), rec("2")]),
    mk_batch([rec("3")]),
    mk_batch([rec("4"), rec("5")]),
  ]
  let expected = sync_bytes(batches)
  let inputs = batches.map(encode_batch)
  for budget in [1, 2, 100] {
    let result = drain(MergeRun::new(inputs, false), budget)
    match result {
      Done(bytes) => assert_true(same_bytes(expected, bytes))
      Failed(e) => abort("分片合并失败: \{e}")
      Running => abort("分片合并未完成")
    }
  }
}

///|
test "merge run：冲突通过 Failed 携带 record id" {
  let batches = [
    mk_batch([rec_with_digest("same", "aa")]),
    mk_batch([rec_with_digest("same", "bb")]),
  ]
  let inputs = batches.map(encode_batch)
  let result = drain(MergeRun::new(inputs, false), 1)
  match result {
    Failed(message) => assert_true(message.contains("same"))
    Done(_) => abort("应报冲突")
    Running => abort("分片合并未完成")
  }
}
