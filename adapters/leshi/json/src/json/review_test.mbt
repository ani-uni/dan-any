// 回归测试：编辑后不回放旧 raw、Ordinal 冲突合并、doc 缺失兜底。

///|
fn det3() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import3(text : String) -> @v3.ImportBatch raise {
  let a = LeshiJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det3())
}

///|
fn texport3(batch : @v3.ImportBatch) -> String raise {
  let a = LeshiJsonAdapter::new()
  let t : &@adapter_api.DanmakuTransformer = a
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, batch))
}

///|
fn record_by_id(batch : @v3.ImportBatch, id : String) -> @v3.DanmakuRecord {
  for r in batch.records {
    if r.id == id {
      return r
    }
  }
  abort("record not found: \{id}")
}

test "编辑 placement 后导出写 3（顶），不回放旧 raw 的 1" {
  let batch = import3(real_segment)
  let rec = record_by_id(batch, "7486966148112101061")
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) => a.placement = @v3.Placement::PLACEMENT_BOTTOM
        None => fail("no appearance")
      }
    None => fail("no data")
  }
  let out = texport3(batch)
  assert_true(out.contains("\"txt\":\"第一次看—SmallGreen\""))
  // 该条原本 position=1，编辑后应写 3；其它条保持原样
  assert_true(out.contains("\"position\":3"))
}

test "编辑正文后不回放旧 raw 正文" {
  let batch = import3(real_segment)
  let rec = record_by_id(batch, "7959600093607101061")
  match rec.data {
    Some(d) =>
      match d.content {
        Some(c) => c.body = @v3.DanmakuContent_Body::Text("已编辑")
        None => fail("no content")
      }
    None => fail("no data")
  }
  let out = texport3(batch)
  assert_true(out.contains("\"txt\":\"已编辑\""))
  assert_true(!out.contains("\"txt\":\"第一次看\""))
}

test "编辑颜色大小写后按语义重生成" {
  let batch = import3(real_segment)
  let rec = record_by_id(batch, "7948166831900101061")
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => f.color_argb = Some(4294967295U)
            None => fail("no font")
          }
        None => fail("no appearance")
      }
    None => fail("no data")
  }
  let out = texport3(batch)
  assert_true(out.contains("\"color\":\"ffffff\""))
}

test "doc 缺失时导出合法默认信封" {
  let batch = import3(real_segment)
  // 清掉 doc 扩展
  for o in batch.origins {
    let exts = o.extensions
    let filtered : Array[@v3.ExtensionPayload] = []
    for e in exts {
      if e.payload_type != @sem.LESHI_EXT_DOC {
        filtered.push(e)
      }
    }
    o.extensions = filtered
  }
  let out = texport3(batch)
  assert_true(out.contains("\"code\":200"))
  let b2 = import3(out)
  assert_eq(b2.records.length(), 6)
}
