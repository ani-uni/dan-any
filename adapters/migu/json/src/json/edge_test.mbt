// 咪咕适配器边界回归测试（针对本会话发现的真实缺陷）。

///|
fn edet() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn eimport(text : String) -> @v3.DanmakuBundle raise {
  let a = MiguJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), edet())
}

///|
enum EResult {
  Ok(@v3.DanmakuBundle)
  Err(Error)
}

///|
fn etry(text : String) -> EResult {
  let a = MiguJsonAdapter::new()
  let r : Result[@v3.DanmakuBundle, Error] = try {
    Ok(@adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), edet()))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(b) => EResult::Ok(b)
    Err(e) => EResult::Err(e)
  }
}

test "缺陷1：commentId 22 位不能经过 Double（精度丢失）" {
  let batch = eimport(real_envelope)
  assert_eq(batch.records[0].id, "6869605871794310072083")
  // 数字串 6869605871794310072083 → Double 会变成 6869605871794310000000
  assert_true(batch.records[0].id != "6869605871794310000000")
}

test "缺陷2：官方响应不按 playtime 排序，导出不得重排" {
  let batch = eimport(real_envelope)
  assert_eq(batch.records[0].id, "6869605871794310072083")
  assert_eq(batch.records[1].id, "18564671401793853136524")
  assert_eq(batch.records[2].id, "16406327351738562416826")
  assert_eq(batch.records[3].id, "17248140271732407807336")
  assert_eq(batch.records[4].id, "16406327351738562416899")
}

test "缺陷3：空 textcolor 必须取官方默认 FBFFFF" {
  let text = "{\"result\":[{\"msg\":\"x\",\"playtime\":1,\"type\":\"6\",\"textcolor\":\"\",\"uid\":\"1\",\"commentId\":\"1\"}]}"
  let batch = eimport(text)
  match batch.records[0].data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => assert_eq(f.color_argb, Some(4294705151U))
            None => assert_false(true)
          }
        None => assert_false(true)
      }
    None => assert_false(true)
  }
}

test "缺陷4：渐变首色优先于 textcolor" {
  let batch = eimport(real_envelope)
  // colorList 首色 #FAD29A = 0xFAD29A，而 textcolor 是空串
  let rec = by_id(batch, "16406327351738562416826")
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => assert_eq(f.color_argb, Some(4294627994U))
            None => assert_false(true)
          }
        None => assert_false(true)
      }
    None => assert_false(true)
  }
}

test "缺陷5：合法 type 4/5/6/0 都无损映射，不记 FieldLoss" {
  let batch = eimport(real_envelope)
  let losses = batch.preservation.unwrap().field_losses
  // 只有渐变 colorList 产生 2 条 FieldLoss，位置映射不产生损失
  let placement_losses = losses.filter(l => l.field_path.contains(".type"))
  assert_eq(placement_losses.length(), 0)
}

test "缺陷6：dan_any 非字符串 → MalformedInput" {
  let text = "{\"result\":[{\"msg\":\"x\",\"playtime\":1,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"uid\":\"1\",\"commentId\":\"1\",\"dan_any\":123}]}"
  match etry(text) {
    EResult::Err(e) => ignore(e)
    EResult::Ok(b) => {
      ignore(b)
      assert_false(true)
    }
  }
}

test "缺陷7：空 result 不坍缩 attachment" {
  let batch = eimport(empty_result)
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.attachments.length(), 1)
}

test "缺陷8：未知键进 raw 不丢失" {
  let text = "{\"result\":[{\"msg\":\"x\",\"playtime\":1,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"uid\":\"1\",\"commentId\":\"1\",\"future_field\":{\"a\":1}}]}"
  let batch = eimport(text)
  let raw = ext(batch.origins[0], @sem.MIGU_EXT_RAW)
  assert_true(raw.contains("future_field"))
}

test "缺陷9：检测不把 dplayer 误判为咪咕" {
  let a = MiguJsonAdapter::new()
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("{\"code\":0,\"data\":[{\"p\":\"1,1,16777215\",\"m\":\"x\"}]}")))
}

test "缺陷10：缺 commentId 不坍缩 origin id" {
  let text = "{\"result\":[{\"msg\":\"a\",\"playtime\":1,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"uid\":\"1\"},{\"msg\":\"b\",\"playtime\":2,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"uid\":\"1\"}]}"
  let batch = eimport(text)
  assert_eq(batch.records.length(), 2)
  assert_true(batch.origins[0].id != batch.origins[1].id)
  for o in batch.origins {
    assert_true(o.source_danmaku is None)
    assert_true(@json_ext.read_platform_id(o) is None)
  }
  let adapter : &@adapter_api.DanmakuAdapter = MiguJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = MiguJsonTransformer::new()
  @contract.assert_no_id_roundtrip_stable(adapter, transformer, @utf8.encode(text))
}
