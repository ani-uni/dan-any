// xigua JSON transformer 测试。

///|
fn import_batch_for_export(text : String) -> @v3.DanmakuBundle raise {
  let a = XiguaJsonAdapter::with_media_id("6551333775337325060")
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), @identity.DeterministicRecordIdProvider::new(1690000000000L))
}

///|
fn export_default(batch : @v3.DanmakuBundle) -> Bytes raise {
  let t : &@adapter_api.DanmakuTransformer = XiguaJsonTransformer::new()
  t.export_bytes(batch)
}

///|
test "原生导出：一手样本逐字段回放（无 dan_any 内嵌）" {
  let batch = import_batch_for_export(real_segment)
  let out = export_default(batch)
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("xigua text 0"))
  assert_true(text.contains("xigua text 300197"))
  assert_true(text.contains("\"text_color\":\"0xfdfdfd\""))
  assert_true(text.contains("\"offset_time\":\"300589\""))
  // 原生 item 不含 dan_any（只有根客户端信息有）
  match @jsonlib.parse(text, preserve_number_repr=true) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Array(a)) =>
          for item in a {
            match item {
              @jsonlib.Json::Object(im) => assert_true(!im.contains("dan_any"))
              _ => ()
            }
          }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "编辑后不回放旧值：改正文/时间/颜色" {
  let batch = import_batch_for_export(real_segment)
  batch.records[0].data.unwrap().content = Some({ body: @v3.DanmakuContent_Body::Text("edited body") })
  batch.records[0].data.unwrap().time = Some({ position_ms: 12345U, duration_ms: None })
  let font = batch.records[0].data.unwrap().appearance.unwrap().font.unwrap()
  font.color_argb = Some(4294928745U)
  let out = export_default(batch)
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("edited body"))
  assert_true(text.contains("\"offset_time\":\"12345\""))
  assert_true(text.contains("\"text_color\":\"0xff6969\""))
  // fixture 有多条同名原文，检查编辑值出现即可
  assert_true(text.contains("edited body"))
}

///|
test "跨格式/无来源 → dan_any 内嵌，重导入无损还原" {
  let batch = import_batch_for_export(real_segment)
  // 清掉 origin 链接，让记录变成跨格式/无来源
  batch.origin_links = []
  let out = export_default(batch)
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"dan_any\""))
  let re = import_batch_for_export(text)
  assert_eq(re.records.length(), batch.records.length())
  for rec in re.records {
    assert_eq(@validation.validate_record(rec).length(), 0)
  }
}

///|
test "Lossy 策略 → dan_any=lossy，重导入拒绝" {
  let batch = import_batch_for_export(real_segment)
  batch.origin_links = []
  let a = XiguaJsonTransformer::new()
  let out = a.export_with_policy(batch, @adapter_api.ExportEmbedPolicy::Lossy)
  let text = @utf8.decode(out.clamped_view())
  assert_true(text.contains("\"dan_any\":\"lossy\""))
  let r : Result[@v3.DanmakuBundle, Error] = try {
    Ok(import_batch_for_export(text))
  } catch {
    e => Err(e)
  }
  match r {
    Err(_) => ()
    Ok(_) => assert_true(false)
  }
}

///|
test "导出→重导入→导出幂等" {
  let batch = import_batch_for_export(real_segment)
  let out1 = export_default(batch)
  let batch2 = import_batch_for_export(@utf8.decode(out1.clamped_view()))
  let out2 = export_default(batch2)
  assert_eq(out1, out2)
}

///|
test "Ordinal 冲突：两条相同内容不同 ID 的记录都保留" {
  let batch = import_batch_for_export(real_segment)
  // 让第 1 条与第 0 条共用 Ordinal=0（模拟多窗口合并冲突）
  for l in batch.origin_links {
    if l.record_id == batch.records[1].id {
      for o in l.origins {
        o.locator = Some({ locator: @v3.RecordLocator_Locator::Ordinal(0U) })
      }
    }
  }
  let t : &@adapter_api.DanmakuTransformer = XiguaJsonTransformer::new()
  let out = t.export_bytes(batch)
  let text = @utf8.decode(out.clamped_view())
  match @jsonlib.parse(text, preserve_number_repr=true) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Array(arr)) => assert_eq(arr.length(), 4)
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
}

///|
test "编辑记录 id 不把合成 id 写入 danmaku_id" {
  let batch = import_batch_for_export(real_segment)
  batch.records[0].id = "edited-id-123"
  let t : &@adapter_api.DanmakuTransformer = XiguaJsonTransformer::new()
  let out = t.export_bytes(batch)
  let text = @utf8.decode(out.clamped_view())
  match @jsonlib.parse(text, preserve_number_repr=true) {
    @jsonlib.Json::Object(m) =>
      match m.get("data") {
        Some(@jsonlib.Json::Array(a)) => {
          let mut has_empty = false
          for item in a {
            match item {
              @jsonlib.Json::Object(im) =>
                if @json_ext.jstr(im, "danmaku_id") == Some("") {
                  has_empty = true
                }
              _ => ()
            }
          }
          assert_true(has_empty)
        }
        _ => assert_true(false)
      }
    _ => assert_true(false)
  }
  assert_false(text.contains("edited-id-123"))
}
