// tucao XML 边界测试：畸形 XML、非 UTF-8、反向转换器哨兵/损坏内嵌、自闭合 <d>、
// 缺 p 属性、detect 非文本输入。

///|
fn edet() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn eimp_bytes(bytes : Bytes) -> @v3.DanmakuBundle raise {
  let a = TucaoXmlAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, bytes, edet())
}

///|
fn eimp(text : String) -> @v3.DanmakuBundle raise {
  eimp_bytes(@utf8.encode(text))
}

///|
/// 返回导入错误（成功则 None）
fn err_of(text : String) -> Error? {
  let r : Result[Unit, Error] = try {
    let _ = eimp(text)
    Ok(())
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => None
    Err(e) => Some(e)
  }
}

///|
fn assert_malformed(e : Error?, needle : String) -> Unit raise {
  match e {
    Some(@adapter_api.AdapterError::MalformedInput(msg)) =>
      assert_true(msg.contains(needle))
    Some(other) => abort("expected MalformedInput, got \{other}")
    None => abort("expected error, got success")
  }
}

///|
test "畸形 XML：根不是 <i> / 未闭合" {
  assert_malformed(err_of("<x><d p='1,1,25,0,1'>a</d></x>"), "<i>")
  assert_malformed(err_of("<i><d p='1,1,25,0,1'>a</d>"), "XML 解析失败")
  assert_malformed(err_of("not xml at all"), "XML 解析失败")
}

///|
test "非 UTF-8 输入：MalformedInput" {
  let bad = Bytes::from_array([0xff, 0xff, 0xff, 0xff])
  let r : Result[Unit, Error] = try {
    let _ = eimp_bytes(bad)
    Ok(())
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => abort("expected MalformedInput")
    Err(@adapter_api.AdapterError::MalformedInput(msg)) =>
      assert_true(msg.contains("UTF-8"))
    Err(other) => abort("unexpected error: \{other}")
  }
  // detect 对非 UTF-8 也不抛错
  let a = TucaoXmlAdapter::new()
  assert_false(@adapter_api.DanmakuAdapter::detect(a, bad))
}

///|
test "反向转换器：lossy 哨兵 → LossyReimportRejected" {
  let text = "<?xml version=\"1.0\" encoding=\"utf-8\"?><i><d p='1,1,25,16777215,1' dan_any='lossy'>x</d></i>"
  match err_of(text) {
    Some(@adapter_api.AdapterError::LossyReimportRejected(msg)) =>
      assert_true(msg.contains("有损"))
    Some(other) => abort("unexpected error: \{other}")
    None => abort("expected LossyReimportRejected")
  }
}

///|
test "反向转换器：损坏的内嵌 hex → MalformedInput" {
  assert_malformed(
    err_of(
      "<?xml version=\"1.0\" encoding=\"utf-8\"?><i><d p='1,1,25,16777215,1' dan_any='deadbeef'>x</d></i>",
    ),
    "内嵌",
  )
  assert_malformed(
    err_of(
      "<?xml version=\"1.0\" encoding=\"utf-8\"?><i><d p='1,1,25,16777215,1' dan_any='zz'>x</d></i>",
    ),
    "hex",
  )
}

///|
test "自闭合 <d>：解析成功但空正文被跳过 + FieldLoss" {
  let batch = eimp(
    "<?xml version=\"1.0\" encoding=\"utf-8\"?><i><d p='1,1,25,16777215,1'/></i>",
  )
  assert_eq(batch.records.length(), 0)
  match batch.preservation {
    Some(p) => {
      assert_eq(p.field_losses.length(), 1)
      assert_eq(p.field_losses[0].field_path, "[0].text")
    }
    None => abort("missing preservation")
  }
  // 原始字节仍是 EXACT_BYTE 附件
  assert_eq(batch.attachments.length(), 1)
}

///|
test "缺 p 属性：全部字段置空但仍导入正文" {
  let batch = eimp(
    "<?xml version=\"1.0\" encoding=\"utf-8\"?><i><d>无 p</d></i>",
  )
  assert_eq(batch.records.length(), 1)
  match batch.records[0].data {
    Some(d) => {
      assert_eq(d.time, None)
      assert_eq(d.send_time, None)
      match d.content.unwrap().body {
        @v3.DanmakuContent_Body::Text(s) => assert_eq(s, "无 p")
        _ => abort("expected Text")
      }
    }
    None => abort("missing data")
  }
  match batch.preservation {
    Some(p) => assert_eq(p.field_losses.length(), 5)
    None => abort("missing preservation")
  }
}

///|
test "根级未知元素与空白被忽略" {
  let text = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<i>\n  <foo>bar</foo>\n  <d p='1,1,25,16777215,1700000000'>a</d>\n</i>"
  let batch = eimp(text)
  assert_eq(batch.records.length(), 1)
}

///|
test "零条但语法合法：</i> 前后空白" {
  let batch = eimp("<?xml version=\"1.0\" encoding=\"utf-8\"?><i>  </i>  ")
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.attachments.length(), 1)
}

///|
test "detect：只有根元素的长文本也接受，JSON 拒绝" {
  let a = TucaoXmlAdapter::new()
  assert_true(
    @adapter_api.DanmakuAdapter::detect(
      a,
      @utf8.encode("<?xml version=\"1.0\" encoding=\"utf-8\"?><i></i>"),
    ),
  )
  assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode("[]")))
  assert_false(
    @adapter_api.DanmakuAdapter::detect(
      a,
      @utf8.encode("<html><body><i>x</i></body></html>"),
    ),
  )
}

///|
test "自闭合根 <i/>：等价空池" {
  let batch = eimp("<?xml version=\"1.0\" encoding=\"utf-8\"?><i/>")
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.attachments.length(), 1)
}

///|
test "保真判定用记录前缀而非子串：前一条的 p[1] 不误判后一条" {
  // 第 1 条 mode 非法（FieldLoss [0].p[1]），第 2 条完全正常；
  // tag="[1]" 的子串匹配会误命中 "[0].p[1]" 的尾部，必须用前缀匹配。
  let text = "<?xml version=\"1.0\" encoding=\"utf-8\"?><i><d p='1,abc,25,16777215,1700000000'>a</d>\n<d p='2,1,25,16777215,1700000001'>b</d>\n</i>"
  let batch = eimp(text)
  assert_eq(batch.records.length(), 2)
  let o0 = batch.origins[0]
  let o1 = batch.origins[1]
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o0).unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
  assert_eq(@json_ext.origin_fidelity(batch.origin_metas, o1).unwrap().semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
}
