// animeko JSON 适配器测试。
//
// 依据：open-ani/animeko 官方 OpenAPI 生成代码（AniDanmaku / AniDanmakuInfo /
// AniDanmakuLocation / DanmakuAniApi）+ 线上实测 199 条（danmaku-cn.myani.org）。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = AnimekoJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn try_import(text : String) -> Result[@v3.DanmakuBundle, Error] {
  try {
    Ok(import_text(text))
  } catch {
    e => Err(e)
  }
}

///|
test "detect：envelope 与裸数组都命中" {
  let a = AnimekoJsonAdapter::new()
  assert_true(
    @adapter_api.DanmakuAdapter::detect(a, @utf8.encode(@json.animeko_response_sample())),
  )
  assert_true(
    @adapter_api.DanmakuAdapter::detect(a, @utf8.encode(@json.animeko_bare_array_sample())),
  )
}

///|
test "detect：与其它平台 JSON 互不误判" {
  let a = AnimekoJsonAdapter::new()
  for s in [
    "{\"count\":0,\"comments\":[]}", // ddplay
    "{\"data\":{\"danmu\":[],\"totalCount\":0}}", // baha
    "{\"status\":0,\"data\":{\"items\":[]}}", // mgtv
    "{\"barrage_list\":[]}", // tencent
    "{\"code\":0,\"data\":[[1,0,16777215,\"a\",\"x\"]]}", // dplayer
    "[{\"text\":\"a\",\"time\":1,\"mode\":0,\"color\":16777215}]", // artplayer
    "{\"code\":1,\"data\":{\"result\":[],\"count\":0,\"scm\":\"0\"}}", // youku
    "{}",
    "[]",
    "not json",
  ] {
    assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(s)))
  }
}

///|
test "import：6 条实测样本逐字段映射" {
  let b = import_text(@json.animeko_response_sample())
  assert_eq(b.records.length(), 6)
  assert_eq(b.origins.length(), 6)
  assert_eq(b.origin_links.length(), 6)
  let r0 = b.records[0]
  assert_eq(r0.id, "00ede863-ddd8-4744-8e5e-564e87d0280a")
  let d0 = r0.data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 415776U)
  assert_eq(d0.appearance.unwrap().placement, @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(d0.appearance.unwrap().font.unwrap().color_argb, Some(4294967295U))
  assert_eq(d0.content.unwrap().body, @v3.DanmakuContent_Body::Text("暴露了"))
  assert_eq(d0.author.unwrap().id.unwrap().domain, "animeko")
  assert_eq(
    d0.author.unwrap().id.unwrap().id,
    "ae22372b-71ee-494b-b002-bfab5b6ac782",
  )
  assert_true(d0.send_time is None)
  // 第 3 条 TOP + 彩色 16762173
  assert_eq(
    b.records[2].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
  assert_eq(
    b.records[2].data.unwrap().appearance.unwrap().font.unwrap().color_argb,
    Some(4294952253U),
  )
}

///|
test "import：synthetic 样本（BOTTOM / playTime=0 / senderId 空）" {
  let b = import_text(@json.animeko_with_synthetic_sample())
  assert_eq(b.records.length(), 3)
  // BOTTOM + playTime 0
  let d1 = b.records[1].data.unwrap()
  assert_eq(d1.appearance.unwrap().placement, @v3.Placement::PLACEMENT_BOTTOM)
  assert_eq(d1.time.unwrap().position_ms, 0U)
  assert_eq(d1.content.unwrap().body, @v3.DanmakuContent_Body::Text("底部弹幕 😀"))
  // senderId 空 → anonymous
  assert_eq(
    b.records[2].data.unwrap().author.unwrap().id.unwrap().id,
    "anonymous",
  )
}

///|
test "import：不发 size_px/opacity/bold/send_time，不发 WeightSignal" {
  let b = import_text(@json.animeko_response_sample())
  for r in b.records {
    let f = r.data.unwrap().appearance.unwrap().font.unwrap()
    assert_true(f.size_px is None)
    assert_true(f.opacity is None)
    assert_true(f.bold is None)
    assert_true(r.data.unwrap().send_time is None)
    assert_eq(r.data.unwrap().classification.unwrap().tags.length(), 0)
  }
  assert_eq(b.weight_signals.length(), 0)
}

///|
test "import：整条原始 item 进 animeko.raw，保 -1 与全部键" {
  let b = import_text(@json.animeko_response_sample())
  let raw = @json_ext.read_ext_object(b.origins[0], @sem.ANIMEKO_EXT_RAW)
  assert_eq(
    raw.get("id").unwrap(),
    @jsonlib.Json::string("00ede863-ddd8-4744-8e5e-564e87d0280a"),
  )
  match raw.get("danmakuInfo") {
    Some(@jsonlib.Json::Object(info)) => {
      assert_eq(info.get("color").unwrap(), @jsonlib.Json::number(-1.0))
      assert_eq(info.get("location").unwrap(), @jsonlib.Json::string("NORMAL"))
      assert_eq(info.get("playTime").unwrap(), @jsonlib.Json::number(415776.0))
    }
    _ => fail("animeko.raw 应含完整 danmakuInfo")
  }
}

///|
test "import：原始字节整块内嵌（EXACT_BYTE）+ 记录级 EXACT_SEMANTIC" {
  let text = @json.animeko_response_sample()
  let bytes = @utf8.encode(text)
  let b = import_text(text)
  assert_eq(b.attachments.length(), 1)
  assert_eq(b.attachments[0].data, bytes)
  assert_eq(
    b.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
  for o in b.origins {
    let f = @json_ext.origin_fidelity(b.origin_metas, o).unwrap()
    assert_eq(f.byte_fidelity, @v3.Fidelity::FIDELITY_EXACT_BYTE)
    assert_eq(f.semantic_fidelity, @v3.Fidelity::FIDELITY_EXACT_SEMANTIC)
  }
  for i, link in b.origin_links {
    match link.origins[0].locator.unwrap().locator {
      @v3.RecordLocator_Locator::Ordinal(n) => assert_eq(n, i.reinterpret_as_uint())
      _ => fail("locator 应为 Ordinal")
    }
  }
}

///|
test "import：边界样本（空文本/非法 location/负时间）" {
  let b = import_text(@json.animeko_edge_sample())
  // 空文本与非法 location 被跳过 → 只剩负时间那条
  assert_eq(b.records.length(), 1)
  let losses = b.preservation.unwrap().field_losses
  assert_true(losses.length() >= 3)
  let d = b.records[0].data.unwrap()
  assert_true(d.time is None)
  assert_eq(d.content.unwrap().body, @v3.DanmakuContent_Body::Text("负时间"))
  assert_eq(
    @json_ext.origin_fidelity(b.origin_metas, b.origins[0]).unwrap().semantic_fidelity,
    @v3.Fidelity::FIDELITY_PARTIAL,
  )
}

///|
test "import：全部记录通过 validate_record" {
  let b = import_text(@json.animeko_response_sample())
  for r in b.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  let b2 = import_text(@json.animeko_with_synthetic_sample())
  for r in b2.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "import：非 JSON / 结构不符 → UnsupportedFormat" {
  match try_import("not json at all") {
    Err(@adapter_api.AdapterError::UnsupportedFormat) => ()
    Err(e) => fail("期望 UnsupportedFormat，得到 \{e}")
    Ok(_) => fail("非 JSON 不应导入成功")
  }
  match try_import("{\"danmakuList\":\"not array\"}") {
    Err(@adapter_api.AdapterError::UnsupportedFormat) => ()
    Err(e) => fail("期望 UnsupportedFormat，得到 \{e}")
    Ok(_) => fail("danmakuList 非数组不应导入成功")
  }
}

///|
test "无 id：origin_id 使用内容摘要退化材料" {
  let text = "{\"danmakuList\":[{\"senderId\":\"s1\",\"danmakuInfo\":{\"playTime\":1000,\"color\":-1,\"text\":\"无 ID\",\"location\":\"NORMAL\"}}]}"
  let b = import_text(text)
  let d = b.records[0].content_digest.unwrap()
  let hex = @crypto.bytes_to_hex_string(d.value)
  assert_eq(
    b.origins[0].id,
    @identity.origin_id_v1(
      "animeko",
      media_id="",
      danmaku_id="digest:\{hex}:0",
      author_id="s1",
    ),
  )
  assert_true(b.origins[0].source_danmaku is None)
  assert_true(@json_ext.read_platform_id(b.origins[0]) is None)
  let adapter : &@adapter_api.DanmakuAdapter = AnimekoJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = AnimekoJsonTransformer::new()
  @contract.assert_no_id_roundtrip_stable(adapter, transformer, @utf8.encode(text))
}
