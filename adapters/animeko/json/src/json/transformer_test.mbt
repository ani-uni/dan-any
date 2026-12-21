// animeko transformer 测试。
//
// 导出形态 = 官方响应 {"danmakuList":[...], "dan_any":{...}}。
// 断言重点（youku 会话教训）：不能只比 content_digest —— 必须额外断言
// "color 回放原始 -1"、"location 回放原始串"、"二次导出字节相同"。

///|
fn build_batch(text : String) -> @v3.DanmakuBundle raise {
  let a = AnimekoJsonAdapter::with_media_id("1353850")
  @adapter_api.DanmakuAdapter::import_bytes(
    a,
    @utf8.encode(text),
    @identity.DeterministicRecordIdProvider::new(1700000000000L),
  )
}

///|
fn export_of(batch : @v3.DanmakuBundle, mode : @adapter_api.ExportEmbedPolicy) -> String raise {
  let t : &@adapter_api.DanmakuTransformer = AnimekoJsonTransformer::with_options(mode)
  @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(t, batch).clamped_view())
}

///|
fn items_in(exported : String) -> Array[@jsonlib.Json] raise {
  let j = @jsonlib.parse(exported)
  match j {
    @jsonlib.Json::Object(o) =>
      match o.get("danmakuList") {
        Some(@jsonlib.Json::Array(a)) => a
        _ => fail("缺 danmakuList 数组")
      }
    _ => fail("顶层应为对象")
  }
}

///|
test "export：字段序与官方一致" {
  let b = build_batch(@json.animeko_response_sample())
  let out = export_of(b, @adapter_api.ExportEmbedPolicy::Embed)
  assert_true(out.has_prefix("{\"danmakuList\":"))
  assert_true(out.contains("\"dan_any\":"))
  let items = items_in(out)
  assert_eq(items.length(), 6)
  match items[0] {
    @jsonlib.Json::Object(o) => {
      assert_eq(o.keys().to_array(), ["id", "senderId", "danmakuInfo"])
      match o.get("danmakuInfo") {
        Some(@jsonlib.Json::Object(info)) =>
          assert_eq(
            info.keys().to_array(),
            ["playTime", "color", "text", "location"],
          )
        _ => fail("缺 danmakuInfo")
      }
    }
    _ => fail("条目应为对象")
  }
}

///|
test "export：color 回放原始 -1（不是 16777215）" {
  let b = build_batch(@json.animeko_response_sample())
  let items = items_in(export_of(b, @adapter_api.ExportEmbedPolicy::Embed))
  match items[0] {
    @jsonlib.Json::Object(o) =>
      match o.get("danmakuInfo") {
        Some(@jsonlib.Json::Object(info)) =>
          assert_eq(info.get("color").unwrap(), @jsonlib.Json::number(-1.0))
        _ => fail("缺 danmakuInfo")
      }
    _ => fail("条目应为对象")
  }
  // 第 3 条彩色 16762173 也要原样
  match items[2] {
    @jsonlib.Json::Object(o) =>
      match o.get("danmakuInfo") {
        Some(@jsonlib.Json::Object(info)) =>
          assert_eq(
            info.get("color").unwrap(),
            @jsonlib.Json::number(16762173.0),
          )
        _ => fail("缺 danmakuInfo")
      }
    _ => fail("条目应为对象")
  }
}

///|
test "export：location 与 playTime 原样" {
  let b = build_batch(@json.animeko_response_sample())
  let items = items_in(export_of(b, @adapter_api.ExportEmbedPolicy::Embed))
  match items[2] {
    @jsonlib.Json::Object(o) =>
      match o.get("danmakuInfo") {
        Some(@jsonlib.Json::Object(info)) => {
          assert_eq(info.get("location").unwrap(), @jsonlib.Json::string("TOP"))
          assert_eq(
            info.get("playTime").unwrap(),
            @jsonlib.Json::number(1142790.0),
          )
        }
        _ => fail("缺 danmakuInfo")
      }
    _ => fail("条目应为对象")
  }
}

///|
test "export：往返后语义不变（重导入 digest 一致）" {
  let b = build_batch(@json.animeko_response_sample())
  let out = export_of(b, @adapter_api.ExportEmbedPolicy::Embed)
  let b2 = build_batch(out)
  assert_eq(b2.records.length(), b.records.length())
  for i, r in b.records {
    assert_eq(b2.records[i].content_digest, r.content_digest)
  }
}

///|
test "export：幂等（二次导出字节相同）" {
  let b = build_batch(@json.animeko_response_sample())
  let once = export_of(b, @adapter_api.ExportEmbedPolicy::Embed)
  let b2 = build_batch(once)
  let twice = export_of(b2, @adapter_api.ExportEmbedPolicy::Embed)
  assert_eq(once, twice)
}

///|
test "export：无 animeko 来源 → 内嵌载体" {
  let b = build_batch(@json.animeko_response_sample())
  let foreign : @v3.DanmakuBundle = {
    records: b.records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let items = items_in(export_of(foreign, @adapter_api.ExportEmbedPolicy::Embed))
  for item in items {
    match item {
      @jsonlib.Json::Object(o) => assert_true(o.contains("dan_any"))
      _ => fail("条目应为对象")
    }
  }
}

///|
test "export：Lossy 模式写 lossy 哨兵，重导入被拒绝" {
  let b = build_batch(@json.animeko_response_sample())
  let foreign : @v3.DanmakuBundle = {
    records: b.records,
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let out = export_of(foreign, @adapter_api.ExportEmbedPolicy::Lossy)
  let items = items_in(out)
  match items[0] {
    @jsonlib.Json::Object(o) =>
      assert_eq(o.get("dan_any").unwrap(), @jsonlib.Json::string("lossy"))
    _ => fail("条目应为对象")
  }
  let reimport = try {
    Ok(build_batch(out))
  } catch {
    @adapter_api.AdapterError::LossyReimportRejected(_) => Err("rejected")
    e => Err("other: \{e}")
  }
  match reimport {
    Err("rejected") => ()
    _ => fail("lossy 产物重导入应被拒绝")
  }
}

///|
test "export：原生来源 → 无 dan_any 载体" {
  let b = build_batch(@json.animeko_response_sample())
  let items = items_in(export_of(b, @adapter_api.ExportEmbedPolicy::Embed))
  for item in items {
    match item {
      @jsonlib.Json::Object(o) => assert_false(o.contains("dan_any"))
      _ => fail("条目应为对象")
    }
  }
}

///|
test "export：根级 dan_any 是结构化产物信息" {
  let b = build_batch(@json.animeko_response_sample())
  let j = @jsonlib.parse(export_of(b, @adapter_api.ExportEmbedPolicy::Embed))
  match j {
    @jsonlib.Json::Object(o) =>
      match o.get("dan_any") {
        Some(@jsonlib.Json::Object(info)) => {
          assert_eq(info.get("client").unwrap(), @jsonlib.Json::string("dan-any"))
          assert_eq(
            info.get("transformer").unwrap(),
            @jsonlib.Json::string("dan_any.transformer.animeko-json"),
          )
          assert_eq(info.get("data").unwrap(), @jsonlib.Json::string("1353850"))
        }
        _ => fail("根级 dan_any 应为对象")
      }
    _ => fail("顶层应为对象")
  }
}
