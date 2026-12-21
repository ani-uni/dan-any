// animeko.db 适配器测试。
//
// fixture 由 /tmp/fx 的 python 脚本按官方 Room schema v29 生成后 base64 内嵌
// （见 testdata.mbt 头注释）。三目标（native/js/wasm-gc）都要跑：
// prowk/moonsqlitefile 是纯 MoonBit，无 FFI。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn b64_bytes(s : String) -> Bytes raise {
  @base64.decode(s)
}

///|
fn import_bytes(a : AnimekoSqliteAdapter, b : Bytes) -> @v3.DanmakuBundle raise {
  @adapter_api.DanmakuAdapter::import_bytes(a, b, det())
}

///|
test "ddl_columns：解析含复合主键与外键子句的 CREATE TABLE" {
  let ddl = "CREATE TABLE danmaku (id TEXT NOT NULL, subjectId INTEGER NOT NULL, episodeId INTEGER NOT NULL, serviceId TEXT NOT NULL, presentationServiceId TEXT NOT NULL, senderId TEXT NOT NULL, content_playTimeMillis INTEGER NOT NULL, content_color INTEGER NOT NULL, content_text TEXT NOT NULL, content_location TEXT NOT NULL, PRIMARY KEY(id), FOREIGN KEY(subjectId) REFERENCES subject_collection(subjectId) ON UPDATE NO ACTION ON DELETE CASCADE, FOREIGN KEY(subjectId, episodeId) REFERENCES episode_collection(subjectId, episodeId) ON UPDATE NO ACTION ON DELETE CASCADE)"
  assert_eq(
    ddl_columns(ddl),
    [
      "id",
      "subjectId",
      "episodeId",
      "serviceId",
      "presentationServiceId",
      "senderId",
      "content_playTimeMillis",
      "content_color",
      "content_text",
      "content_location",
    ],
  )
}

///|
test "detect：SQLite 魔数 + danmaku 表" {
  let a = AnimekoSqliteAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, b64_bytes(@db.basic_db_b64())))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, b"not a sqlite file at all"))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, b""))
  assert_false(@adapter_api.DanmakuAdapter::detect(a, b"{\"danmakuList\":[]}"))
}

///|
test "import：basic.db 3 条逐字段映射" {
  let b = import_bytes(AnimekoSqliteAdapter::new(), b64_bytes(@db.basic_db_b64()))
  assert_eq(b.records.length(), 3)
  assert_eq(b.origins.length(), 3)
  assert_eq(b.records[0].id, "cd9e9e0a-45bc-4aa6-a5f7-489e85796c8c")
  let d0 = b.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 599940U)
  assert_eq(d0.appearance.unwrap().font.unwrap().color_argb, Some(4294967295U))
  assert_eq(d0.appearance.unwrap().placement, @v3.Placement::PLACEMENT_SCROLL_RTL)
  assert_eq(d0.content.unwrap().body, @v3.DanmakuContent_Body::Text("前方高能"))
  assert_eq(
    d0.author.unwrap().id.unwrap().id,
    "2dee6e65-fd54-47e1-998d-78c0a69e5d24",
  )
  assert_eq(
    b.records[1].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
  assert_eq(b.records[1].data.unwrap().time.unwrap().position_ms, 50155U)
  assert_eq(
    b.records[2].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_BOTTOM,
  )
  assert_eq(b.records[2].data.unwrap().time.unwrap().position_ms, 0U)
  assert_eq(
    b.records[2].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("底部弹幕 😀"),
  )
}

///|
test "import：媒体标识用 subjectId:episodeId" {
  let b = import_bytes(AnimekoSqliteAdapter::new(), b64_bytes(@db.basic_db_b64()))
  assert_eq(@json_ext.origin_source_media(b.origin_metas, b.origins[0]).unwrap().media_id, "253:1027")
  assert_eq(@json_ext.origin_source_media(b.origin_metas, b.origins[2]).unwrap().media_id, "253:1028")
}

///|
test "import：serviceId / presentationServiceId 进 animeko.source" {
  let b = import_bytes(AnimekoSqliteAdapter::new(), b64_bytes(@db.basic_db_b64()))
  let src = @json_ext.read_ext_object(b.origins[1], @sem.ANIMEKO_EXT_SOURCE)
  assert_eq(src.get("serviceId").unwrap(), @jsonlib.Json::string("Dandanplay"))
  assert_eq(
    src.get("presentationServiceId").unwrap(),
    @jsonlib.Json::string("Bilibili"),
  )
  assert_eq(src.get("subjectId").unwrap(), @jsonlib.Json::number(253.0))
  assert_eq(src.get("episodeId").unwrap(), @jsonlib.Json::number(1027.0))
}

///|
test "import：整行进 animeko.raw（保 10 列原值）" {
  let b = import_bytes(AnimekoSqliteAdapter::new(), b64_bytes(@db.basic_db_b64()))
  let raw = @json_ext.read_ext_object(b.origins[0], @sem.ANIMEKO_EXT_RAW)
  assert_eq(raw.get("content_color").unwrap(), @jsonlib.Json::number(-1.0))
  assert_eq(
    raw.get("content_location").unwrap(),
    @jsonlib.Json::string("NORMAL"),
  )
  assert_eq(raw.get("serviceId").unwrap(), @jsonlib.Json::string("Animeko"))
  assert_eq(
    raw.get("content_text").unwrap(),
    @jsonlib.Json::string("前方高能"),
  )
}

///|
test "import：WAL 副文件读最新已提交快照" {
  let main = b64_bytes(@db.wal_main_b64())
  let wal = b64_bytes(@db.wal_db_b64())
  // 只读主文件 → 只有已 checkpoint 的 1 条
  let only_main = import_bytes(AnimekoSqliteAdapter::new(), main)
  assert_eq(only_main.records.length(), 1)
  assert_eq(
    only_main.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("主文件里的弹幕"),
  )
  // 带 WAL → 读到 WAL 里的第 2 条（快照含未 checkpoint 的提交）
  let with_wal = import_bytes(AnimekoSqliteAdapter::with_wal(wal), main)
  assert_eq(with_wal.records.length(), 2)
  assert_eq(
    with_wal.records[1].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Text("只在 WAL 里的弹幕"),
  )
  assert_eq(
    with_wal.records[1].data.unwrap().appearance.unwrap().placement,
    @v3.Placement::PLACEMENT_TOP,
  )
  // 两个字节块都内嵌
  assert_eq(with_wal.attachments.length(), 2)
  assert_eq(with_wal.attachments[0].data, main)
  assert_eq(with_wal.attachments[1].data, wal)
  // WAL 事实进扩展
  let w = @json_ext.read_ext_object(with_wal.origins[0], @sem.ANIMEKO_EXT_WAL)
  assert_eq(w.get("wal").unwrap(), @jsonlib.Json::boolean(true))
}

///|
test "import：WAL 模式但未提供 WAL → note 提示" {
  let main = b64_bytes(@db.wal_main_b64())
  let b = import_bytes(AnimekoSqliteAdapter::new(), main)
  let note = b.preservation.unwrap().note.unwrap()
  assert_true(note.contains("WAL"))
}

///|
test "import：溢出页长文本（3002 字）完整读出" {
  let b = import_bytes(AnimekoSqliteAdapter::new(), b64_bytes(@db.long_db_b64()))
  assert_eq(b.records.length(), 2)
  match b.records[1].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => {
      assert_eq(t.length(), 3002)
      assert_true(t.has_suffix("尾巴"))
    }
    _ => fail("应为文本")
  }
}

///|
test "import：全部记录通过 validate_record" {
  let b = import_bytes(AnimekoSqliteAdapter::new(), b64_bytes(@db.basic_db_b64()))
  for r in b.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  let b2 = import_bytes(AnimekoSqliteAdapter::new(), b64_bytes(@db.long_db_b64()))
  for r in b2.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "import：原始字节整块内嵌（EXACT_BYTE）" {
  let bytes = b64_bytes(@db.basic_db_b64())
  let b = import_bytes(AnimekoSqliteAdapter::new(), bytes)
  assert_eq(b.attachments[0].data, bytes)
  assert_eq(
    b.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
  for o in b.origins {
    assert_eq(@json_ext.origin_fidelity(b.origin_metas, o).unwrap().byte_fidelity, @v3.Fidelity::FIDELITY_EXACT_BYTE)
    assert_eq(
      @json_ext.origin_fidelity(b.origin_metas, o).unwrap().semantic_fidelity,
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
    )
  }
}

///|
test "import：非 SQLite 字节 → MalformedInput" {
  let r = try {
    Ok(import_bytes(AnimekoSqliteAdapter::new(), b"not a sqlite file at all"))
  } catch {
    @adapter_api.AdapterError::MalformedInput(_) => Err("malformed")
    e => Err("other: \{e}")
  }
  match r {
    Err("malformed") => ()
    _ => fail("非 SQLite 应报 MalformedInput")
  }
}

///|
test "import：空输入 → 报错" {
  let r = try {
    Ok(import_bytes(AnimekoSqliteAdapter::new(), b""))
  } catch {
    @adapter_api.AdapterError::MalformedInput(_) => Err("malformed")
    @adapter_api.AdapterError::UnsupportedFormat => Err("unsupported")
    e => Err("other: \{e}")
  }
  match r {
    Err("malformed") => ()
    Err("unsupported") => ()
    _ => fail("空输入应报错")
  }
}
