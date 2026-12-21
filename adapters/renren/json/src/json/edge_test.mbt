// 人人视频适配器边界回归测试。

///|
fn edet() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn eimport(text : String) -> @v3.DanmakuBundle raise {
  let a = RenrenJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), edet())
}

///|
enum EResult {
  Ok(@v3.DanmakuBundle)
  Err(Error)
}

///|
fn etry(text : String) -> EResult {
  let r : Result[@v3.DanmakuBundle, Error] = try {
    Ok(eimport(text))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(b) => EResult::Ok(b)
    Err(e) => EResult::Err(e)
  }
}

///|
fn eext(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
test "记录全部通过 validate_record" {
  let batch = eimport(real_static)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

test "正常样本无 FieldLoss" {
  let batch = eimport(real_static)
  assert_eq(batch.preservation.unwrap().field_losses.length(), 0)
}

test "空文本跳过但原始字节保留" {
  let text = "[{\"d\":\"\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.attachments[0].data, @utf8.encode(text))
  assert_true(
    batch.preservation.unwrap().field_losses.any(l => l.reason.contains("空文本")),
  )
}

test "纯空白文本跳过" {
  let text = "[{\"d\":\"   \",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  assert_eq(batch.records.length(), 0)
}

test "非对象元素跳过 + FieldLoss" {
  let text = "[123,{\"d\":\"ok\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  assert_eq(batch.records.length(), 1)
  assert_true(
    batch.preservation.unwrap().field_losses.any(l => l.reason.contains("非对象")),
  )
  let skipped = eext(batch.origins[0], "renren.skipped")
  assert_true(skipped.contains("items"))
}

test "空文本与非对象条目保留序位供导出合并" {
  let text = "[{\"d\":\"ok1\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"},{\"d\":\"\",\"p\":\"2.000,1,25,16777215,0,0,1,3,0,0,0\",\"a\":\"\",\"e\":\"\"},99,{\"d\":\"ok2\",\"p\":\"4.000,1,25,16777215,0,0,1,4,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  assert_eq(batch.records.length(), 2)
  let skipped = eext(batch.origins[0], "renren.skipped")
  match skipped.get("items") {
    Some(@jsonlib.Json::Array(a)) => assert_eq(a.length(), 2)
    _ => fail("skipped items")
  }
}

test "d 缺失/非字符串：整份文件 UnsupportedFormat" {
  for text in ["[{\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\"}]", "[{\"d\":7,\"p\":\"1\"}]"] {
    match etry(text) {
      Ok(b) => {
        ignore(b)
        fail("\{text} 应当拒绝")
      }
      Err(e) =>
        match e {
          @adapter_api.AdapterError::UnsupportedFormat => ()
          _ => fail("应当是 UnsupportedFormat")
        }
    }
  }
}

test "p 缺失仍保留正文，时间/颜色/ID 置空并记损失" {
  let text = "[{\"d\":\"no p\",\"a\":\"\"},{\"d\":\"no p2\",\"a\":\"\"}]"
  let batch = eimport(text)
  assert_eq(batch.records.length(), 2)
  assert_true(batch.records[0].id != batch.records[1].id)
  assert_true(batch.origins[0].id != batch.origins[1].id)
  assert_eq(batch.preservation.unwrap().field_losses.length(), 4)
}

test "p[0] 秒 12.3456 四舍五入为 12346ms" {
  let text = "[{\"d\":\"x\",\"p\":\"12.3456,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  assert_eq(batch.records[0].data.unwrap().time.unwrap().position_ms, 12346U)
}

test "p[0] 负数/溢出/非数字置空并记损失，raw 原串保留" {
  for p in [
    "-1.000,1,25,16777215,0,0,1,2,0,0,0",
    "4294968.000,1,25,16777215,0,0,1,2,0,0,0",
    "abc,1,25,16777215,0,0,1,2,0,0,0",
  ] {
    let text = "[{\"d\":\"x\",\"p\":\"" + p + "\",\"a\":\"\",\"e\":\"\"}]"
    let batch = eimport(text)
    assert_true(batch.records[0].data.unwrap().time is None)
    let raw = eext(batch.origins[0], "renren.raw")
    match raw.get("p") {
      Some(@jsonlib.Json::String(s)) => assert_eq(s, p)
      _ => fail("p 原串应当保留")
    }
  }
}

test "p[3] 越界/非数字颜色置空并记损失" {
  for p in [
    "1.000,1,25,16777216,0,0,1,2,0,0,0",
    "1.000,1,25,-1,0,0,1,2,0,0,0",
    "1.000,1,25,red,0,0,1,2,0,0,0",
  ] {
    let text = "[{\"d\":\"x\",\"p\":\"" + p + "\",\"a\":\"\",\"e\":\"\"}]"
    let batch = eimport(text)
    assert_true(batch.records[0].data.unwrap().appearance.unwrap().font.unwrap().color_argb is None)
  }
}

test "p[4] 非法时间置空并记损失" {
  let text = "[{\"d\":\"x\",\"p\":\"1.000,1,25,16777215,1000,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  assert_true(batch.records[0].data.unwrap().send_time is None)
  assert_true(
    batch.preservation.unwrap().field_losses.any(l => l.field_path.contains("p[4]")),
  )
}

test "p[3]/p[4] 超长十进制不回绕成合法值" {
  let text = "[{\"d\":\"x\",\"p\":\"1.000,1,25,18446744073709551616,18446745752149364617,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  let d = batch.records[0].data.unwrap()
  assert_true(d.appearance.unwrap().font.unwrap().color_argb is None)
  assert_true(d.send_time is None)
  let losses = batch.preservation.unwrap().field_losses
  assert_true(losses.any(l => l.field_path.contains("p[3]")))
  assert_true(losses.any(l => l.field_path.contains("p[4]")))
}

test "p[0] 超长数字不发生 Int64 回绕" {
  let p = "9223372036854776000,1,25,16777215,0,0,1,2,0,0,0"
  let text = "[{\"d\":\"x\",\"p\":\"" + p + "\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  assert_true(batch.records[0].data.unwrap().time is None)
}

test "p 非字符串：正文保留，p 原值进 raw" {
  let text = "[{\"d\":\"x\",\"p\":123,\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  assert_eq(batch.records.length(), 1)
  let raw = eext(batch.origins[0], "renren.raw")
  match raw.get("p") {
    Some(@jsonlib.Json::Number(n, ..)) => assert_eq(n, 123.0)
    _ => fail("数值 p 应当进 raw")
  }
  let a = RenrenJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_eq(out, text)
}

test "a 非字符串进 raw，原生导出不把它改写成空串" {
  let text = "[{\"d\":\"x\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":123,\"e\":\"\"}]"
  let batch = eimport(text)
  let raw = eext(batch.origins[0], "renren.raw")
  assert_true(raw.contains("a"))
  let author = eext(batch.origins[0], "renren.author")
  assert_eq(author.length(), 0)
  let a = RenrenJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_eq(out, text)
}

test "p 多余段原值进 raw 且导出逐字回放" {
  let p = "1.000,1,25,16777215,0,0,1,2,0,0,0,extra1,extra2"
  let text = "[{\"d\":\"x\",\"p\":\"" + p + "\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  let a = RenrenJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_eq(out, text)
}

test "畸形 envelope 抛 UnsupportedFormat" {
  for s in ["", "not json", "{}", "[]", "[{\"d\":\"x\"}]"] {
    match etry(s) {
      Ok(b) => {
        ignore(b)
        fail("\{s} 应当拒绝")
      }
      Err(e) =>
        match e {
          @adapter_api.AdapterError::UnsupportedFormat => ()
          _ => fail("应当是 UnsupportedFormat")
        }
    }
  }
}

test "dan_any 非字符串 → MalformedInput" {
  let text = "[{\"d\":\"x\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\",\"dan_any\":123}]"
  match etry(text) {
    Ok(b) => {
      ignore(b)
      fail("dan_any 非字符串应当拒绝")
    }
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(_) => ()
        _ => fail("应当是 MalformedInput")
      }
  }
}

test "无效记录产生 PARTIAL，正常记录 EXACT_SEMANTIC" {
  let text = "[{\"d\":\"x\",\"p\":\"bad\",\"a\":\"\",\"e\":\"\"},{\"d\":\"y\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity, @v3.Fidelity::FIDELITY_PARTIAL)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity, @v3.Fidelity::FIDELITY_EXACT_SEMANTIC)
}

test "notes 说明 11 段语义与不映射项" {
  let batch = eimport(real_static)
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("SCROLL_RTL"))
  assert_true(note.contains("size_px"))
  assert_true(note.contains("WeightSignal"))
  assert_true(note.contains("createTime"))
  assert_true(note.contains("p[9]"))
}

test "空 a / 空 e 逐字节回放" {
  let text = "[{\"d\":\"x\",\"p\":\"1.000,1,25,16777215,0,0,1,2,0,0,0\",\"a\":\"\",\"e\":\"\"}]"
  let batch = eimport(text)
  let a = RenrenJsonTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_eq(out, text)
}
