// 5dm 弹幕 JSON 适配器 / 转换器测试。

///|
fn encode_import_options(o : @v3.AdapterImportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(
    try {
      o.write(buf)
      Ok(())
    } catch {
      e => Err(e)
    },
  )
  buf.to_bytes()
}

///|
fn encode_export_options(o : @v3.AdapterExportOptions) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(
    try {
      o.write(buf)
      Ok(())
    } catch {
      e => Err(e)
    },
  )
  buf.to_bytes()
}

///|
fn mixed_sample() -> String {
  "{\"code\":0,\"data\":[[8.04,0,16777215,\"0\",\"滚动\"],[9,1,\"#ff0000\",\"u\",\"顶部\"],{\"id\":5,\"time\":11.5,\"type\":\"bottom\",\"color\":\"rgb(0,255,0)\",\"text\":\"对象\"}]}"
}

///|
fn records_sample() -> String {
  "{\"code\":\"0\",\"records\":[{\"cid\":\"c9\",\"progress\":2.5,\"position\":\"top\",\"bcolor\":\"#80FF0000\",\"author\":\"alice\",\"content\":\"alt\"},{\"id\":\"t2\",\"time\":3,\"type\":2,\"color\":\"rgba(0,0,255,0.5)\",\"user\":\"bob\",\"text\":\"rgba\"},[\"4.25\",\"scroll\",\"#123456\",\"\",\"tuple\"]]}"
}

///|
fn foreign_batch() -> @v3.DanmakuBundle {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 5000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "bili", id: "mid-x" }) }),
    classification: Some({ tags: [@v3.Tag::TAG_ADVANCED] }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(0xFF00FF00U),
        opacity: Some(80U),
        gradient: None,
        bold: Some(false),
      }),
    }),
    content: Some({
      body: @v3.DanmakuContent_Body::Native(@utf8.encode("<bas>x</bas>")),
    }),
    send_time: Some({ seconds: 1764400000L, nanos: 0 }),
  }
  {
    records: [
      {
        id: "foreign-1",
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
      },
    ],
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
}

///|
test "detect：5dm 形态命中，纯数值 DPlayer / ddplay / XML / 非 0 code 不命中" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  // records envelope（空数组也命中）
  assert_true(adapter.detect(@utf8.encode("{\"records\":[]}")))
  // 对象条目：time/progress + text/content
  assert_true(
    adapter.detect(@utf8.encode("{\"data\":[{\"time\":1,\"text\":\"x\"}]}")),
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":[{\"progress\":1.5,\"content\":\"x\"}]}"),
    ),
  )
  // 元组条目：字符串 type 或字符串 color
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":[[1,\"top\",16777215,\"u\",\"x\"]]}"),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":[[1,0,\"#ff0000\",\"u\",\"x\"]]}"),
    ),
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"data\":[[1,0,\"rgba(0,0,0,0.5)\",\"u\",\"x\"]]}"),
    ),
  )
  // code 字符串 "0" 接受
  assert_true(adapter.detect(@utf8.encode("{\"code\":\"0\",\"records\":[]}")))
  // 负样本：纯数值 DPlayer 五元组不劫持
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"code\":0,\"data\":[[12.34,0,16777215,\"author-a\",\"滚动弹幕\"]]}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(@utf8.encode("{\"data\":[[1,0,255,\"u\",\"x\"]]}")) ==
    false,
  )
  // 空 data 不算 5dm
  assert_true(adapter.detect(@utf8.encode("{\"code\":0,\"data\":[]}")) == false)
  // ddplay comments / 5dm comments 键存在均拒绝
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1,1,0,u\",\"m\":\"x\"}]}",
      ),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode(
        "{\"comments\":[],\"data\":[{\"time\":1,\"text\":\"x\"}]}",
      ),
    ) ==
    false,
  )
  // XML / 非法 JSON
  assert_true(
    adapter.detect(
      @utf8.encode("<i><d p=\"1,1,25,16777215,0,0,0,0,x\">y</d></i>"),
    ) ==
    false,
  )
  assert_true(adapter.detect(@utf8.encode("not json")) == false)
  assert_true(adapter.detect(@utf8.encode("{}")) == false)
  // 非 0 code（含字符串/非法类型）不命中
  assert_true(
    adapter.detect(@utf8.encode("{\"code\":1,\"records\":[]}")) == false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"code\":\"1\",\"data\":[{\"time\":1,\"text\":\"x\"}]}"),
    ) ==
    false,
  )
  assert_true(
    adapter.detect(
      @utf8.encode("{\"code\":null,\"data\":[{\"time\":1,\"text\":\"x\"}]}"),
    ) ==
    false,
  )
}

///|
test "官方响应：records 与 data 按序号配对提供官方 ID 和列表元数据" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::with_media_id(
    "56062:1:1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let text = "{\"code\":0,\"records\":[{\"id\":1311268,\"time\":3.182,\"text\":\"／\"},{\"id\":1351927,\"time\":7.089,\"text\":\"何异味\"}],\"data\":[[3.182,0,16777215,\"0\",\"／\"],[7.089,1,104601,\"339666\",\"何异味\"]]}"
  let batch = adapter.import_bytes(@utf8.encode(text), idp)
  assert_eq(batch.records.length(), 2)
  assert_eq(batch.records[0].id, "1311268")
  assert_eq(batch.records[1].id, "1351927")
  assert_eq(
    batch.origins[0].source_danmaku.unwrap(),
    { domain: "5dm", id: "1311268" },
  )
  assert_eq(
    batch.origins[0].id,
    @identity.origin_id_v1(
      "5dm",
      media_id="56062:1:1",
      danmaku_id="1311268",
      author_id="anonymous",
    ),
  )
  assert_eq(@json_ext.read_platform_id(batch.origins[0]), Some("1311268"))
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.time.unwrap().position_ms, 7089U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(
    d1.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFF019899U,
  )
  assert_eq(d1.author.unwrap().id.unwrap(), { domain: "5dm", id: "339666" })
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 导出保留官方 records+data 同序配对与数字 ID
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("records") is Some(@jsonlib.Json::Array(meta))
  guard! m.get("data") is Some(@jsonlib.Json::Array(rows))
  assert_eq(meta.length(), 2)
  assert_eq(rows.length(), 2)
  guard! meta[0] is @jsonlib.Json::Object(m0)
  assert_eq(m0.get("id"), Some(@jsonlib.Json::number(1311268.0)))
  guard! meta[1] is @jsonlib.Json::Object(m1)
  assert_eq(m1.get("id"), Some(@jsonlib.Json::number(1351927.0)))
  // 重导入：官方 ID 还原一致
  let back = adapter.import_bytes(out, idp)
  assert_eq(back.records.length(), 2)
  assert_eq(back.records[0].id, "1311268")
  assert_eq(back.records[1].id, "1351927")
}

///|
fn assert_5dm_malformed(text : String) -> Unit raise {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let raised = Ref(false)
  let r : Result[Unit, Error] = try {
    ignore(adapter.import_bytes(@utf8.encode(text), idp))
    Ok(())
  } catch {
    e => {
      if e is @adapter_api.AdapterError::MalformedInput(_) {
        raised.val = true
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(raised.val)
}

///|
test "多 origin 归因：原生 5dm 优先于 restored 与非 5dm（与顺序无关）" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764400000000L)
  let base = adapter.import_bytes(
    @utf8.encode(
      "{\"code\":0,\"records\":[{\"id\":101,\"time\":1,\"text\":\"A\"}],\"data\":[[1,0,16777215,\"0\",\"A\"]]}",
    ),
    idp,
  )
  let native = base.origins[0]
  let restored : @v3.OriginRecord = {
    ..native,
    id: "restored-origin",
    source_danmaku: None,
    extensions: [
      { payload_type: "5dm.extra",
        data: @utf8.encode("{\"shape\":\"array\",\"type\":0,\"color\":16777215,\"user\":\"0\"}"),
      },
      @dan_any.make_restored_carrier_ext("5dm", "dan_any"),
    ],
  }
  let att_restored : @v3.OriginAttachment = {
    origin_id: restored.id,
    locator: None,
    raw: None,
  }
  let att_native : @v3.OriginAttachment = {
    origin_id: native.id,
    locator: None,
    raw: None,
  }
  let foreign_meta : @v3.OriginMeta = {
    platform: "bili",
    format: "bili.json",
    source_media: None,
    adapter_id: "dan_any.adapter.bili",
    adapter_version: "0.1.0",
    default_fidelity: None,
    extensions: [],
  }
  let foreign_meta_idx = base.origin_metas.length().reinterpret_as_uint()
  let merged_metas = base.origin_metas.copy()
  merged_metas.push(foreign_meta)
  let foreign_origin : @v3.OriginRecord = {
    ..native,
    id: "other-origin",
    meta_index: foreign_meta_idx,
    source_danmaku: None,
    extensions: [],
  }
  let att_other : @v3.OriginAttachment = {
    origin_id: foreign_origin.id,
    locator: None,
    raw: None,
  }
  let rid = base.records[0].id
  let batch_rf : @v3.DanmakuBundle = {
    ..base,
    origin_metas: merged_metas,
    origins: [foreign_origin, restored, native],
    origin_links: [
      { record_id: rid, origins: [att_other, att_restored, att_native] },
    ],
  }
  let batch_nf : @v3.DanmakuBundle = {
    ..base,
    origins: [native, restored, foreign_origin],
    origin_links: [
      { record_id: rid, origins: [att_native, att_restored, att_other] },
    ],
  }
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out_rf = transformer.export_bytes(batch_rf)
  let out_nf = transformer.export_bytes(batch_nf)
  assert_eq(out_rf, out_nf)
  let root = @jsonlib.parse(@utf8.decode(out_rf.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("records") is Some(@jsonlib.Json::Array(meta))
  guard! meta[0] is @jsonlib.Json::Object(m0)
  assert_eq(m0.get("id"), Some(@jsonlib.Json::number(101.0)))
  guard! m.get("data") is Some(@jsonlib.Json::Array(rows))
  guard! rows[0] is @jsonlib.Json::Array(row)
  assert_eq(row.length(), 5)
}

///|
test "官方 records/data 校验：长度、对齐、records 形态与缺失 id 均报 MalformedInput" {
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"id\":1,\"time\":1,\"text\":\"A\"}],\"data\":[]}",
  )
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"id\":1,\"time\":1,\"text\":\"A\"}],\"data\":[[1,0,16777215,\"u\",\"A\"],[2,0,16777215,\"u\",\"B\"]]}",
  )
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"id\":111,\"time\":1,\"text\":\"A\"}],\"data\":[[2,0,16777215,\"u\",\"B\"]]}",
  )
  assert_5dm_malformed("{\"code\":0,\"records\":{},\"data\":[]}")
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[1],\"data\":[[1,0,16777215,\"u\",\"A\"]]}",
  )
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"time\":1,\"text\":\"A\"}],\"data\":[[1,0,16777215,\"u\",\"A\"]]}",
  )
  // records 条目畸形 + data 条目不可解析：仍须先报 records 错误
  assert_5dm_malformed("{\"code\":0,\"records\":[1],\"data\":[1]}")
  // 对象 data 自带 id 与 records.id 冲突（含 records.id 为 null 的场景）
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"id\":111,\"time\":1,\"text\":\"A\"}],\"data\":[{\"id\":\"222\",\"time\":1,\"text\":\"A\"}]}",
  )
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"id\":null,\"time\":1,\"text\":\"A\"}],\"data\":[{\"id\":\"222\",\"time\":1,\"text\":\"A\"}]}",
  )
  // records[i] 只支持 id（不再回退 cid）；data 非数组也报错
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"cid\":\"5\",\"time\":1,\"text\":\"A\"}],\"data\":[[1,0,16777215,\"u\",\"A\"]]}",
  )
  assert_5dm_malformed("{\"code\":0,\"records\":[],\"data\":{}}")
  assert_5dm_malformed("{\"code\":0,\"records\":[],\"data\":\"bad\"}")
  // 十进制精确值不同（虽四舍五入到毫秒相同）仍视为对齐冲突
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"id\":1,\"time\":1.0001,\"text\":\"A\"}],\"data\":[[1.0004,0,16777215,\"u\",\"A\"]]}",
  )
  // 坏 time/text 交给条级 FieldLoss 跳过，不因对齐校验升级为整文件失败
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764400000000L)
  let neg = adapter.import_bytes(
    @utf8.encode(
      "{\"code\":0,\"records\":[{\"id\":1,\"time\":-1,\"text\":\"A\"}],\"data\":[[-1,0,16777215,\"u\",\"A\"]]}",
    ),
    idp,
  )
  assert_eq(neg.records.length(), 0)
  assert_true(
    neg.preservation.unwrap().field_losses.iter().any(l => l.field_path == "[0][0]"),
  )
  let bad_text = adapter.import_bytes(
    @utf8.encode(
      "{\"code\":0,\"records\":[{\"id\":1,\"time\":1,\"text\":\"A\"}],\"data\":[[1,0,16777215,\"u\",123]]}",
    ),
    idp,
  )
  assert_eq(bad_text.records.length(), 0)
  assert_true(
    bad_text.preservation.unwrap().field_losses.iter().any(l => l.field_path == "[0][4]"),
  )
  // 等价十进制写法（1.0 vs 1、01 vs 1）视为对齐
  let equiv = adapter.import_bytes(
    @utf8.encode(
      "{\"code\":0,\"records\":[{\"id\":1,\"time\":1.0,\"text\":\"A\"}],\"data\":[[1,0,16777215,\"u\",\"A\"]]}",
    ),
    idp,
  )
  assert_eq(equiv.records.length(), 1)
  assert_eq(equiv.records[0].id, "1")
  let leading_zero = adapter.import_bytes(
    @utf8.encode(
      "{\"code\":0,\"records\":[{\"id\":1,\"time\":\"01\",\"text\":\"A\"}],\"data\":[[1,0,16777215,\"u\",\"A\"]]}",
    ),
    idp,
  )
  assert_eq(leading_zero.records.length(), 1)
  assert_eq(leading_zero.records[0].id, "1")
  // 数量级不同（有效数字相同）必须报对齐冲突
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"id\":1,\"time\":1.5,\"text\":\"A\"}],\"data\":[[0.15,0,16777215,\"u\",\"A\"]]}",
  )
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"id\":1,\"time\":0.5,\"text\":\"A\"}],\"data\":[[5,0,16777215,\"u\",\"A\"]]}",
  )
  assert_5dm_malformed(
    "{\"code\":0,\"records\":[{\"id\":1,\"time\":1,\"text\":\"A\"}],\"data\":[[0.1,0,16777215,\"u\",\"A\"]]}",
  )
  // 非法指数写法两侧均不可解析：对齐跳过，由条级时间校验记录 FieldLoss
  let exp_bad = adapter.import_bytes(
    @utf8.encode(
      "{\"code\":0,\"records\":[{\"id\":1,\"time\":\"1e\",\"text\":\"A\"}],\"data\":[[\"1e\",0,16777215,\"u\",\"A\"]]}",
    ),
    idp,
  )
  assert_eq(exp_bad.records.length(), 0)
  assert_true(
    exp_bad.preservation.unwrap().field_losses.iter().any(l => l.field_path == "[0][0]"),
  )
}

///|
test "无官方 ID 的原生/跨格式记录导出 records id=null，重导入不伪造平台 ID" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1764400000000L)
  let text = "{\"code\":0,\"data\":[[1,0,16777215,\"u\",\"A\"]]}"
  let batch1 = adapter.import_bytes(@utf8.encode(text), idp)
  assert_eq(batch1.records.length(), 1)
  assert_true(batch1.origins[0].source_danmaku is None)
  assert_true(
    batch1.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.platform_id"),
  )
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out = transformer.export_bytes(batch1)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("records") is Some(@jsonlib.Json::Array(meta))
  guard! meta[0] is @jsonlib.Json::Object(m0)
  assert_true(m0.get("id") is Some(@jsonlib.Json::Null))
  let idp2 = @identity.DeterministicRecordIdProvider::new(1764400000000L)
  let batch2 = adapter.import_bytes(out, idp2)
  assert_eq(batch2.records.length(), 1)
  assert_eq(batch2.origins[0].id, batch1.origins[0].id)
  assert_true(batch2.origins[0].source_danmaku is None)
  assert_true(
    batch2.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.platform_id"),
  )
  // 显式 records.id:null 的官方形态输入应接受且不建立平台身份
  let null_meta = adapter.import_bytes(
    @utf8.encode(
      "{\"code\":0,\"records\":[{\"id\":null,\"time\":1,\"text\":\"A\"}],\"data\":[[1,0,16777215,\"u\",\"A\"]]}",
    ),
    idp2,
  )
  assert_eq(null_meta.records.length(), 1)
  assert_true(null_meta.origins[0].source_danmaku is None)
  assert_true(
    null_meta.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.platform_id"),
  )
  // 跨格式记录导出同样不得把原记录 ID 当官方 5dm ID；二次导出须继续带 dan_any 载体
  let out_foreign = transformer.export_bytes(foreign_batch())
  let root_f = @jsonlib.parse(@utf8.decode(out_foreign.clamped_view()))
  guard! root_f is @jsonlib.Json::Object(mf)
  guard! mf.get("records") is Some(@jsonlib.Json::Array(meta_f))
  guard! meta_f[0] is @jsonlib.Json::Object(mf0)
  assert_true(mf0.get("id") is Some(@jsonlib.Json::Null))
  let back_f = adapter.import_bytes(out_foreign, idp2)
  assert_eq(back_f.records.length(), 1)
  assert_eq(back_f.records[0].id, "foreign-1")
  assert_true(back_f.origins[0].source_danmaku is None)
  assert_true(
    back_f.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.platform_id"),
  )
  let out_foreign2 = transformer.export_bytes(back_f)
  let root_f2 = @jsonlib.parse(@utf8.decode(out_foreign2.clamped_view()))
  guard! root_f2 is @jsonlib.Json::Object(mf2)
  guard! mf2.get("records") is Some(@jsonlib.Json::Array(meta_f2))
  guard! meta_f2[0] is @jsonlib.Json::Object(mf20)
  assert_true(mf20.get("id") is Some(@jsonlib.Json::Null))
  guard! mf2.get("data") is Some(@jsonlib.Json::Array(rows_f2))
  guard! rows_f2[0] is @jsonlib.Json::Array(row_f2)
  assert_eq(row_f2.length(), 6)
  let back_f2 = adapter.import_bytes(out_foreign2, idp2)
  assert_eq(back_f2.records.length(), 1)
  assert_eq(back_f2.records[0].id, "foreign-1")
  assert_eq(
    back_f2.records[0].content_digest.unwrap(),
    back_f.records[0].content_digest.unwrap(),
  )
  // 剥离 dan_any.restored_carrier 后不凭 fidelity note 识别为恢复来源：按原生 5dm 导出且无载体
  let stripped_exts = back_f.origins[0]
    .extensions
    .iter()
    .filter(e => e.payload_type != @dan_any.RESTORED_CARRIER_EXT_TYPE)
    .collect()
  let stripped_bundle : @v3.DanmakuBundle = {
    ..back_f,
    origins: [{ ..back_f.origins[0], extensions: stripped_exts }],
  }
  let stripped_out = transformer.export_bytes(stripped_bundle)
  let root_s = @jsonlib.parse(@utf8.decode(stripped_out.clamped_view()))
  guard! root_s is @jsonlib.Json::Object(ms)
  guard! ms.get("data") is Some(@jsonlib.Json::Array(rows_s))
  guard! rows_s[0] is @jsonlib.Json::Array(row_s)
  assert_eq(row_s.length(), 5)
  // extra.user 与当前记录作者不一致时输出规范 user（不盲目回放 extra）
  let fixed_exts = back_f.origins[0]
    .extensions
    .map(e =>
      if e.payload_type == "5dm.extra" {
        {
          ..e,
          data: @utf8.encode(
            "{\"shape\":\"array\",\"type\":1,\"color\":65280,\"user\":\"0\"}",
          ),
        }
      } else {
        e
      }
    )
  let mismatch_bundle : @v3.DanmakuBundle = {
    ..back_f,
    origins: [{ ..back_f.origins[0], extensions: fixed_exts }],
  }
  let out_mismatch = transformer.export_bytes(mismatch_bundle)
  let root_mm = @jsonlib.parse(@utf8.decode(out_mismatch.clamped_view()))
  guard! root_mm is @jsonlib.Json::Object(mmm)
  guard! mmm.get("data") is Some(@jsonlib.Json::Array(rows_mm))
  guard! rows_mm[0] is @jsonlib.Json::Array(row_mm)
  guard! row_mm[3] is @jsonlib.Json::String(user_mm)
  assert_eq(user_mm, "mid-x")
}

///|
test "恢复记录忽略外层不可信 id/user；重复记录 ID 导入保留并由 import_dedupe 折叠" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out_f = transformer.export_bytes(foreign_batch())
  let root_f = @jsonlib.parse(@utf8.decode(out_f.clamped_view()))
  guard! root_f is @jsonlib.Json::Object(mf)
  guard! mf.get("data") is Some(@jsonlib.Json::Array(rows_f))
  guard! rows_f[0] is @jsonlib.Json::Array(row_f)
  guard! row_f[5] is @jsonlib.Json::String(emb)
  let legacy = "{\"code\":0,\"records\":[{\"id\":999,\"time\":5,\"text\":\"<bas>x</bas>\"}],\"data\":[[5,1,65280,\"u\",\"<bas>x</bas>\",\"" + emb + "\"]]}"
  let idp = @identity.DeterministicRecordIdProvider::new(1764400000000L)
  let lb = adapter.import_bytes(@utf8.encode(legacy), idp)
  assert_eq(lb.records.length(), 1)
  assert_eq(lb.records[0].id, "foreign-1")
  @contract.assert_bundle_contract(lb)
  assert_true(lb.origins[0].source_danmaku is None)
  assert_true(lb.origins[0].source_author is None)
  assert_true(
    lb.origins[0].extensions.iter().all(e => e.payload_type != "dan_any.platform_id"),
  )
  assert_eq(
    lb.origins[0].id,
    @identity.origin_id_v1(
      "5dm",
      media_id="",
      danmaku_id="restored:foreign-1",
      author_id="anonymous",
    ),
  )
  // 重复恢复记录 id：导入保留两条，import_dedupe 折叠为一条
  let dup = "{\"code\":0,\"data\":[[5,1,65280,\"u\",\"<bas>x</bas>\",\"" + emb + "\"],[5,1,65280,\"u\",\"<bas>x</bas>\",\"" + emb + "\"]]}"
  let idp2 = @identity.DeterministicRecordIdProvider::new(1764400000000L)
  let db = adapter.import_bytes(@utf8.encode(dup), idp2)
  assert_eq(db.records.length(), 2)
  assert_eq(db.records[0].id, "foreign-1")
  assert_eq(db.records[1].id, "foreign-1")
  @contract.assert_bundle_contract(db)
  assert_true(
    db.preservation
      .unwrap()
      .field_losses
      .iter()
      .all(l => l.field_path != "[1].dan_any"),
  )
  let (db_deduped, _) = @processing.import_dedupe(db)
  assert_eq(db_deduped.records.length(), 1)
  assert_eq(db_deduped.records[0].id, "foreign-1")
  @contract.assert_bundle_contract(db_deduped)
  // 重复原生记录 id：导入保留两条，import_dedupe 折叠为一条
  let dup_native = "{\"code\":0,\"records\":[{\"id\":101,\"time\":1,\"text\":\"A\"},{\"id\":101,\"time\":2,\"text\":\"B\"}],\"data\":[[1,0,16777215,\"u\",\"A\"],[2,0,16777215,\"u\",\"B\"]]}"
  let idp3 = @identity.DeterministicRecordIdProvider::new(1764400000000L)
  let nb = adapter.import_bytes(@utf8.encode(dup_native), idp3)
  assert_eq(nb.records.length(), 2)
  assert_eq(nb.records[0].id, "101")
  assert_eq(nb.records[1].id, "101")
  @contract.assert_bundle_contract(nb)
  assert_true(
    nb.preservation.unwrap().field_losses.iter().all(l => l.field_path != "[1].id"),
  )
  let (nb_deduped, _) = @processing.import_dedupe(nb)
  assert_eq(nb_deduped.records.length(), 1)
  assert_eq(nb_deduped.records[0].id, "101")
  guard! nb_deduped.records[0].data.unwrap().content.unwrap().body is @v3.DanmakuContent_Body::Text(bt)
  assert_eq(bt, "B")
}

///|
test "导出 records id：仅规范非负整数输出数字，其它输出字符串" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let text = "{\"code\":0,\"data\":[{\"id\":\"001\",\"time\":1,\"text\":\"a\"},{\"id\":\"+1\",\"time\":2,\"text\":\"b\"},{\"id\":\" 1 \",\"time\":3,\"text\":\"c\"},{\"id\":\"-1\",\"time\":4,\"text\":\"d\"},{\"id\":\"9999999999999999\",\"time\":5,\"text\":\"e\"},{\"id\":\"123\",\"time\":6,\"text\":\"f\"},{\"id\":\"0\",\"time\":7,\"text\":\"g\"}]}"
  let batch = adapter.import_bytes(@utf8.encode(text), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("records") is Some(@jsonlib.Json::Array(meta))
  assert_eq(meta.length(), 7)
  for i in 0..<5 {
    guard! meta[i] is @jsonlib.Json::Object(obj)
    assert_true(obj.get("id") is Some(@jsonlib.Json::String(_)))
  }
  guard! meta[5] is @jsonlib.Json::Object(obj5)
  guard! obj5.get("id") is Some(@jsonlib.Json::Number(n5, ..))
  assert_eq(n5, 123.0)
  guard! meta[6] is @jsonlib.Json::Object(obj6)
  guard! obj6.get("id") is Some(@jsonlib.Json::Number(n6, ..))
  assert_eq(n6, 0.0)
  // 导出 JSON 必须可被严格解析（原实现 001/+1 会产生非法 JSON）
  let reparsed = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! reparsed is @jsonlib.Json::Object(_)
  let back = adapter.import_bytes(out, idp)
  assert_eq(back.records.length(), 7)
  assert_eq(back.records[0].id, "001")
  assert_eq(back.records[1].id, "+1")
  assert_eq(back.records[2].id, " 1 ")
  assert_eq(back.records[3].id, "-1")
  assert_eq(back.records[4].id, "9999999999999999")
  assert_eq(back.records[5].id, "123")
  assert_eq(back.records[6].id, "0")
  // 15 位规范整数仍输出 JSON 数字
  let boundary = adapter.import_bytes(
    @utf8.encode(
      "{\"code\":0,\"data\":[{\"id\":\"123456789012345\",\"time\":1,\"text\":\"x\"}]}",
    ),
    idp,
  )
  let out_b = transformer.export_bytes(boundary)
  let root_b = @jsonlib.parse(@utf8.decode(out_b.clamped_view()))
  guard! root_b is @jsonlib.Json::Object(mb)
  guard! mb.get("records") is Some(@jsonlib.Json::Array(meta_b))
  guard! meta_b[0] is @jsonlib.Json::Object(mb0)
  guard! mb0.get("id") is Some(@jsonlib.Json::Number(nb, ..))
  assert_eq(nb, 123456789012345.0)
}

///|
test "混合数组/对象导入：字段映射、来源、扩展、定位与校验" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let bytes = @utf8.encode(mixed_sample())
  let batch = adapter.import_bytes(bytes, idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.origins.length(), 3)
  assert_eq(batch.origin_links.length(), 3)
  // 记录 0：数值 8.04 秒、数值 type/color、匿名 user "0"
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 8040U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(
    d0.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  assert_true(d0.appearance.unwrap().font.unwrap().opacity is None)
  assert_true(d0.appearance.unwrap().font.unwrap().size_px is None)
  assert_true(d0.author is None)
  assert_true(d0.send_time is None)
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(t0)
  assert_eq(t0, "滚动")
  // 记录 1：字符串 "#ff0000"、字符串 type "top"、作者 u
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.time.unwrap().position_ms, 9000U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  assert_eq(
    d1.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFF0000U,
  )
  assert_eq(d1.author.unwrap().id.unwrap(), { domain: "5dm", id: "u" })
  guard! d1.content.unwrap().body is @v3.DanmakuContent_Body::Text(t1)
  assert_eq(t1, "顶部")
  // 记录 2：对象形态 id=5、rgba 颜色、bottom、无作者
  assert_eq(batch.records[2].id, "5")
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.time.unwrap().position_ms, 11500U)
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  assert_eq(
    d2.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFF00FF00U,
  )
  assert_true(d2.author is None)
  guard! d2.content.unwrap().body is @v3.DanmakuContent_Body::Text(t2)
  assert_eq(t2, "对象")
  // 全部记录通过语义验证
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
  // 来源记录与字段
  assert_true(@json_ext.origin_source_media(batch.origin_metas, batch.origins[0]) is None)
  assert_eq(@json_ext.origin_platform(batch.origin_metas, batch.origins[0]), "5dm")
  assert_eq(@json_ext.origin_format(batch.origin_metas, batch.origins[0]), "5dm.json")
  assert_eq(
    @json_ext.origin_adapter_id(batch.origin_metas, batch.origins[0]),
    "dan_any.adapter.5dm-json",
  )
  assert_true(batch.origins[0].source_danmaku is None)
  assert_true(batch.origins[0].source_author is None)
  assert_eq(
    batch.origins[1].source_author.unwrap(),
    { domain: "5dm", id: "u" },
  )
  assert_eq(
    batch.origins[2].source_danmaku.unwrap(),
    { domain: "5dm", id: "5" },
  )
  assert_true(batch.origins[2].source_author is None)
  // 5dm.extra 扩展：shape / type / color / user 原始值
  let exts0 = batch.origins[0]
    .extensions
    .iter()
    .filter(e => e.payload_type == "5dm.extra")
    .collect()
  assert_eq(exts0.length(), 1)
  let extra0 = @jsonlib.parse(@utf8.decode(exts0[0].data.clamped_view()))
  guard! extra0 is @jsonlib.Json::Object(em0)
  guard! em0.get("shape") is Some(@jsonlib.Json::String(shape0))
  assert_eq(shape0, "array")
  guard! em0.get("type") is Some(@jsonlib.Json::Number(type0, ..))
  assert_eq(type0, 0.0)
  guard! em0.get("color") is Some(@jsonlib.Json::Number(color0, ..))
  assert_eq(color0, 16777215.0)
  guard! em0.get("user") is Some(@jsonlib.Json::String(user0))
  assert_eq(user0, "0")
  // 对象条目的平台弹幕 ID 扩展
  assert_eq(@json_ext.read_platform_id(batch.origins[2]), Some("5"))
  // 原始字节附件与 Ordinal 定位
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, bytes)
  assert_eq(
    batch.attachments[0].sha256,
    Bytes::from_array(@crypto.sha256(bytes)),
  )
  for i in 0..<3 {
    guard! batch.origin_links[i].origins[0].locator is Some(loc)
    guard! loc.locator is @v3.RecordLocator_Locator::Ordinal(o)
    assert_eq(o, i.reinterpret_as_uint())
  }
  assert_eq(batch.weight_signals.length(), 0)
  assert_eq(batch.preservation.unwrap().field_losses.length(), 0)
}

///|
test "records 回退与对象别名字段：progress/position/bcolor/author/content、ARGB opacity" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(records_sample()), idp)
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.records[0].id, "c9")
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 2500U)
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  let f0 = d0.appearance.unwrap().font.unwrap()
  assert_eq(f0.color_argb.unwrap(), 0x80FF0000U)
  assert_eq(f0.opacity, Some(50U))
  assert_eq(d0.author.unwrap().id.unwrap(), { domain: "5dm", id: "alice" })
  guard! d0.content.unwrap().body is @v3.DanmakuContent_Body::Text(s0)
  assert_eq(s0, "alt")
  // rgba 忽略 alpha，按不透明 ARGB 映射
  let d1 = batch.records[1].data.unwrap()
  assert_eq(d1.time.unwrap().position_ms, 3000U)
  assert_eq(d1.appearance.unwrap().placement, @v3.PLACEMENT_BOTTOM)
  assert_eq(
    d1.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFF0000FFU,
  )
  assert_true(d1.appearance.unwrap().font.unwrap().opacity is None)
  assert_eq(d1.author.unwrap().id.unwrap(), { domain: "5dm", id: "bob" })
  // 元组里的字符串时间/type/color，空 user
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.time.unwrap().position_ms, 4250U)
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  assert_eq(
    d2.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFF123456U,
  )
  assert_true(d2.author is None)
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "import_bytes_with_config：media_id 注入 source_media" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let cfg = encode_import_options({
    ..@v3.AdapterImportOptions::default(),
    media_id: Some("media-42"),
  })
  let batch = adapter.import_bytes_with_config(
    @utf8.encode(mixed_sample()),
    idp,
    cfg,
  )
  assert_eq(batch.origins.length(), 3)
  assert_eq(
    @json_ext.origin_source_media(batch.origin_metas, batch.origins[0]).unwrap(),
    { platform: "5dm", media_id: "media-42" },
  )
  assert_eq(
    @json_ext.origin_source_media(batch.origin_metas, batch.origins[2]).unwrap(),
    { platform: "5dm", media_id: "media-42" },
  )
  // 空配置保持无 media_id
  let clean = adapter.import_bytes_with_config(
    @utf8.encode(mixed_sample()),
    idp,
    Bytes::make(0, b'\x00'),
  )
  assert_true(@json_ext.origin_source_media(clean.origin_metas, clean.origins[0]) is None)
}

///|
test "畸形字段：非法时间/类型/空文本跳过或 FieldLoss，颜色回退默认值" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let text = "{\"data\":[[-1,0,16777215,\"u\",\"负时间\"],[1,9,16777215,\"u\",\"非法type\"],[2,0,16777215,\"u\",\"   \"],[3,0,\"bad\",\"0\",\"白\"],[4,0,16777215,\"u\",\"ok\"]]}"
  let batch = adapter.import_bytes(@utf8.encode(text), idp)
  // 记录 0（负时间）与记录 2（空文本）被跳过
  assert_eq(batch.records.length(), 3)
  assert_eq(batch.origins.length(), 3)
  assert_eq(batch.records[0].data.unwrap().time.unwrap().position_ms, 1000U)
  assert_eq(
    batch.records[0].data.unwrap().appearance.unwrap().placement,
    @v3.PLACEMENT_SCROLL_RTL,
  )
  // type 非法 → 记录级 PARTIAL
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  let paths = batch.preservation.unwrap().field_losses.map(l => l.field_path)
  assert_true(paths.contains("[0][0]"))
  assert_true(paths.contains("[1][1]"))
  assert_true(paths.contains("[2][4]"))
  // 颜色非法回退 0xFFFFFFFF；user "0" 视为匿名
  let d_bad_color = batch.records[1].data.unwrap()
  assert_eq(
    d_bad_color.appearance.unwrap().font.unwrap().color_argb.unwrap(),
    0xFFFFFFFFU,
  )
  assert_true(d_bad_color.author is None)
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[1]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[2]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
  }
}

///|
test "逆向导入：lossy 标记与损坏/非字符串载体被拒绝" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  // 数组形态 lossy
  let lossy_arr = @utf8.encode(
    "{\"data\":[[1,0,16777215,\"u\",\"x\",\"lossy\"]]}",
  )
  let r1 : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(lossy_arr, idp),
  ) catch {
    e => Err(e)
  }
  match r1 {
    Ok(_) => fail("有损产物重导入必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(msg) =>
          assert_true(msg.contains("5dm"))
        _ => fail("错误类型应为 LossyReimportRejected")
      }
  }
  // 对象形态 lossy
  let lossy_obj = @utf8.encode(
    "{\"data\":[{\"time\":1,\"type\":0,\"color\":255,\"text\":\"x\",\"dan_any\":\"lossy\"}]}",
  )
  let r2 : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(lossy_obj, idp),
  ) catch {
    e => Err(e)
  }
  match r2 {
    Ok(_) => fail("对象形态 lossy 必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("错误类型应为 LossyReimportRejected")
      }
  }
  // 损坏的内嵌载体（非法 hex）
  let bad = @utf8.encode(
    "{\"data\":[[1,0,16777215,\"u\",\"x\",\"zz\"]]}",
  )
  let r3 : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(bad, idp),
  ) catch {
    e => Err(e)
  }
  match r3 {
    Ok(_) => fail("损坏的内嵌载体必须拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(msg) =>
          assert_true(msg.contains("5dm"))
        _ => fail("错误类型应为 MalformedInput")
      }
  }
  // 非字符串 dan_any 字段
  let bad_type = @utf8.encode(
    "{\"data\":[[1,0,16777215,\"u\",\"x\",123]]}",
  )
  let r4 : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(bad_type, idp),
  ) catch {
    e => Err(e)
  }
  match r4 {
    Ok(_) => fail("非字符串内嵌载体必须拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(msg) =>
          assert_true(msg.contains("内嵌载体非字符串"))
        _ => fail("错误类型应为 MalformedInput")
      }
  }
}

///|
test "原生导出 round-trip：五元组还原、原值回放、根 dan_any 与摘要一致" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::with_media_id(
    "m-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(mixed_sample()), idp)
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(
    @utf8.decode(out.clamped_view()),
    preserve_number_repr=true,
  )
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("dan_any") is Some(@jsonlib.Json::Object(info))
  guard! info.get("client") is Some(@jsonlib.Json::String(client))
  assert_eq(client, "dan-any")
  guard! info.get("transformer") is Some(@jsonlib.Json::String(tr))
  assert_eq(tr, "dan_any.transformer.5dm-json")
  guard! info.get("data") is Some(@jsonlib.Json::String(data))
  assert_eq(data, "m-1")
  guard! m.get("code") is Some(@jsonlib.Json::Number(code, ..))
  assert_eq(code, 0.0)
  guard! m.get("data") is Some(@jsonlib.Json::Array(rows))
  assert_eq(rows.length(), 3)
  // 原生 5dm 来源：无第 6 段
  guard! rows[0] is @jsonlib.Json::Array(r0)
  assert_eq(r0.length(), 5)
  guard! r0[0] is @jsonlib.Json::Number(_, repr~)
  assert_eq(repr, Some("8.04"))
  guard! r0[1] is @jsonlib.Json::Number(type0, ..)
  assert_eq(type0, 0.0)
  guard! r0[2] is @jsonlib.Json::Number(color0, ..)
  assert_eq(color0, 16777215.0)
  guard! r0[3] is @jsonlib.Json::String(user0)
  assert_eq(user0, "0")
  guard! r0[4] is @jsonlib.Json::String(text0)
  assert_eq(text0, "滚动")
  // 第 2 条保留原始数值 type 与 #RRGGBB 颜色串
  guard! rows[1] is @jsonlib.Json::Array(r1)
  guard! r1[1] is @jsonlib.Json::Number(type1, ..)
  assert_eq(type1, 1.0)
  guard! r1[2] is @jsonlib.Json::String(color1)
  assert_eq(color1, "#ff0000")
  guard! r1[3] is @jsonlib.Json::String(user1)
  assert_eq(user1, "u")
  // 第 3 条保留原始字符串 type 与 rgb() 颜色串
  guard! rows[2] is @jsonlib.Json::Array(r2)
  guard! r2[1] is @jsonlib.Json::String(type2)
  assert_eq(type2, "bottom")
  guard! r2[2] is @jsonlib.Json::String(color2)
  assert_eq(color2, "rgb(0,255,0)")
  guard! r2[3] is @jsonlib.Json::String(user2)
  assert_eq(user2, "")
  // 重导入语义摘要一致
  let back = adapter.import_bytes(out, idp)
  assert_eq(back.records.length(), 3)
  for i in 0..<3 {
    assert_eq(
      back.records[i].content_digest.unwrap(),
      batch.records[i].content_digest.unwrap(),
    )
    assert_eq(back.records[i].data.unwrap(), batch.records[i].data.unwrap())
  }
}

///|
test "跨格式 Embed / Lossy / Pure 与配置导出" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = foreign_batch()
  // Embed 默认：第 6 段 hex(DanmakuRecord)，重导入无损还原
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out = transformer.export_bytes(batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  assert_true(m.get("dan_any") is Some(@jsonlib.Json::Object(_)))
  guard! m.get("data") is Some(@jsonlib.Json::Array(rows))
  guard! rows[0] is @jsonlib.Json::Array(row)
  assert_eq(row.length(), 6)
  guard! row[1] is @jsonlib.Json::Number(type_val, ..)
  assert_eq(type_val, 1.0)
  guard! row[2] is @jsonlib.Json::Number(color_val, ..)
  assert_eq(color_val, 65280.0)
  guard! row[3] is @jsonlib.Json::String(author)
  assert_eq(author, "mid-x")
  guard! row[4] is @jsonlib.Json::String(content)
  assert_eq(content, "<bas>x</bas>")
  guard! row[5] is @jsonlib.Json::String(embedded)
  assert_true(embedded.length() > 0)
  assert_true(embedded != "lossy")
  let back = adapter.import_bytes(out, idp)
  assert_eq(back.records.length(), 1)
  assert_eq(back.records[0].id, "foreign-1")
  assert_eq(
    back.records[0].content_digest.unwrap(),
    batch.records[0].content_digest.unwrap(),
  )
  let d_back = back.records[0].data.unwrap()
  assert_eq(d_back.author.unwrap().id.unwrap(), { domain: "bili", id: "mid-x" })
  assert_eq(d_back.send_time.unwrap(), { seconds: 1764400000L, nanos: 0 })
  assert_eq(d_back.appearance.unwrap().font.unwrap().opacity, Some(80U))
  assert_true(d_back.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  assert_eq(@validation.validate_record(back.records[0]).length(), 0)
  // Lossy：第 6 段 "lossy"，重导入被拒绝
  let lossy : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let out_lossy = lossy.export_bytes(batch)
  let root_l = @jsonlib.parse(@utf8.decode(out_lossy.clamped_view()))
  guard! root_l is @jsonlib.Json::Object(ml)
  guard! ml.get("data") is Some(@jsonlib.Json::Array(rows_l))
  guard! rows_l[0] is @jsonlib.Json::Array(row_l)
  assert_eq(row_l.length(), 6)
  guard! row_l[5] is @jsonlib.Json::String(flag)
  assert_eq(flag, "lossy")
  let r_lossy : Result[@v3.DanmakuBundle, Error] = try Ok(
    adapter.import_bytes(out_lossy, idp),
  ) catch {
    e => Err(e)
  }
  match r_lossy {
    Ok(_) => fail("Lossy 产物重导入必须被拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("错误类型应为 LossyReimportRejected")
      }
  }
  // Pure：根 dan_any 与第 6 段均省略
  let pure : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Pure,
  )
  let out_pure = pure.export_bytes(batch)
  let root_p = @jsonlib.parse(@utf8.decode(out_pure.clamped_view()))
  guard! root_p is @jsonlib.Json::Object(mp)
  assert_true(mp.get("dan_any") is None)
  guard! mp.get("data") is Some(@jsonlib.Json::Array(rows_p))
  guard! rows_p[0] is @jsonlib.Json::Array(row_p)
  assert_eq(row_p.length(), 5)
  // 配置导出：EXPORT_EMBED_MODE_NONE → 同 Pure
  let none_cfg = encode_export_options({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE),
  })
  let out_cfg = transformer.export_bytes_with_config(batch, none_cfg)
  let root_c = @jsonlib.parse(@utf8.decode(out_cfg.clamped_view()))
  guard! root_c is @jsonlib.Json::Object(mc)
  assert_true(mc.get("dan_any") is None)
  guard! mc.get("data") is Some(@jsonlib.Json::Array(rows_c))
  guard! rows_c[0] is @jsonlib.Json::Array(row_c)
  assert_eq(row_c.length(), 5)
  // 配置：LOSSY → 第 6 段 lossy
  let lossy_cfg = encode_export_options({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_LOSSY),
  })
  let out_lcfg = transformer.export_bytes_with_config(batch, lossy_cfg)
  let root_lc = @jsonlib.parse(@utf8.decode(out_lcfg.clamped_view()))
  guard! root_lc is @jsonlib.Json::Object(mlc)
  guard! mlc.get("data") is Some(@jsonlib.Json::Array(rows_lc))
  guard! rows_lc[0] is @jsonlib.Json::Array(row_lc)
  guard! row_lc[5] is @jsonlib.Json::String(flag_c)
  assert_eq(flag_c, "lossy")
}

///|
test "FiveDmJsonExportSession：分片预算与单次导出逐字节一致" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::with_media_id(
    "m-1",
  )
  let idp : &@identity.RecordIdProvider = @identity.DeterministicRecordIdProvider::new(
    1764400000000L,
  )
  let batch = adapter.import_bytes(@utf8.encode(mixed_sample()), idp)
  let transformer = @json.FiveDmJsonTransformer::new()
  let one_shot = @adapter_api.DanmakuTransformer::export_bytes(transformer, batch)
  for budget in [1, 7, 1000] {
    let session = @json.FiveDmJsonExportSession::new(transformer, batch)
    let mut out : Bytes = Bytes::make(0, b'\x00')
    let mut steps = 0
    while steps < 1000 {
      steps += 1
      match session.step(budget) {
        @adapter_api.ExportStep::Running(_, _) => ()
        @adapter_api.ExportStep::Done(bytes) => {
          out = bytes
          break
        }
      }
    }
    if budget == 1 {
      assert_true(steps > 1)
    }
    assert_eq(out, one_shot)
  }
  // new_with_config 会话与 export_bytes_with_config 一致
  let none_cfg = encode_export_options({
    ..@v3.AdapterExportOptions::default(),
    embed_mode: Some(@v3.ExportEmbedMode::EXPORT_EMBED_MODE_NONE),
  })
  let session_cfg = @json.FiveDmJsonExportSession::new_with_config(
    transformer,
    batch,
    none_cfg,
  )
  let mut out_cfg : Bytes = Bytes::make(0, b'\x00')
  let mut n = 0
  while n < 1000 {
    n += 1
    match session_cfg.step(2) {
      @adapter_api.ExportStep::Running(_, _) => ()
      @adapter_api.ExportStep::Done(bytes) => {
        out_cfg = bytes
        break
      }
    }
  }
  assert_eq(
    out_cfg,
    @adapter_api.DanmakuTransformer::export_bytes_with_config(
      transformer,
      batch,
      none_cfg,
    ),
  )
}

///|
test "统一契约：native/restored/lossy/pure/order/no-id 往返" {
  let adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::with_media_id(
    "m-1",
  )
  let native_transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  @contract.assert_native_roundtrip(
    adapter,
    native_transformer,
    @utf8.encode(mixed_sample()),
  )
  @contract.assert_restored_roundtrip(
    adapter,
    native_transformer,
    @contract.sample_foreign_bundle(),
  )
  let lossy : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let pure : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Pure,
  )
  @contract.assert_lossy_and_pure(
    adapter,
    lossy,
    pure,
    @contract.sample_foreign_bundle(),
  )
  let base = adapter.import_bytes(
    @utf8.encode(
      "{\"code\":0,\"records\":[{\"id\":101,\"time\":1,\"text\":\"A\"}],\"data\":[[1,0,16777215,\"u\",\"A\"]]}",
    ),
    @identity.DeterministicRecordIdProvider::new(1764400000000L),
  )
  let native_origin : @v3.OriginRecord = {
    ..base.origins[0],
    meta_index: 0U,
  }
  let (restored_origin, _) = @dan_any.build_restored_origin(
    platform="5dm",
    format="5dm.json",
    adapter_id=@json.FIVEDM_JSON_ID,
    adapter_version="0.1.0",
    restored=base.records[0],
    media_id="m-1",
    ordinal=0,
  )
  let foreign_origin : @v3.OriginRecord = {
    ..native_origin,
    id: "foreign-origin",
    meta_index: 1U,
    source_danmaku: None,
    source_author: None,
    extensions: [],
  }
  @contract.assert_origin_order_invariant(
    native_transformer,
    base.records[0],
    native_origin,
    restored_origin,
    foreign_origin,
    origin_metas=[
      {
        platform: "5dm",
        format: "5dm.json",
        source_media: Some({ platform: "5dm", media_id: "native-media-1" }),
        adapter_id: @json.FIVEDM_JSON_ID,
        adapter_version: "0.1.0",
        default_fidelity: None,
        extensions: [],
      },
      {
        platform: "bili",
        format: "bili.json",
        source_media: Some({ platform: "foreign", media_id: "foreign-media-999" }),
        adapter_id: "dan_any.adapter.bili",
        adapter_version: "0.1.0",
        default_fidelity: None,
        extensions: [],
      },
    ],
  )
  let no_id_adapter : &@adapter_api.DanmakuAdapter = @json.FiveDmJsonAdapter::new()
  @contract.assert_no_id_roundtrip_stable(
    no_id_adapter,
    native_transformer,
    @utf8.encode(
      "{\"code\":0,\"data\":[[1,0,16777215,\"u\",\"无 id 甲\"],[2,0,16777215,\"u\",\"无 id 乙\"]]}",
    ),
  )
}

///|
test "恢复来源忽略外层 5dm.extra：按记录语义导出 type/color/user" {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 2000U, duration_ms: None }),
    author: None,
    classification: Some({ tags: [] }),
    appearance: Some({
      placement: @v3.PLACEMENT_TOP,
      font: Some({
        size_px: None,
        color_argb: Some(0xFFFF0000U),
        opacity: None,
        gradient: None,
        bold: None,
      }),
    }),
    content: Some({ body: @v3.DanmakuContent_Body::Text("恢复正文") }),
    send_time: None,
  }
  let record : @v3.DanmakuRecord = {
    id: "restored-1",
    data: Some(data),
    content_digest: Some(@digest.semantic_digest(data)),
  }
  let extra : @v3.ExtensionPayload = { payload_type: "5dm.extra",
    data: @utf8.encode(
      "{\"shape\":\"array\",\"type\":\"top\",\"color\":\"#ff0000\",\"user\":\"stale-user\"}",
    ),
  }
  let (origin, link) = @dan_any.build_restored_origin(
    platform="5dm",
    format="5dm.json",
    adapter_id=@json.FIVEDM_JSON_ID,
    adapter_version="0.1.0",
    restored=record,
    media_id="",
    ordinal=0,
    extra_extensions=[extra],
  )
  let batch : @v3.DanmakuBundle = {
    records: [record],
    origins: [origin],
    origin_links: [link],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas: [],
  }
  let transformer : &@adapter_api.DanmakuTransformer = @json.FiveDmJsonTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(transformer, batch)
  let root = @jsonlib.parse(@utf8.decode(out.clamped_view()))
  guard! root is @jsonlib.Json::Object(m)
  guard! m.get("data") is Some(@jsonlib.Json::Array(rows))
  guard! rows[0] is @jsonlib.Json::Array(row)
  guard! row[1] is @jsonlib.Json::Number(type_val, ..)
  assert_eq(type_val, 1.0)
  guard! row[2] is @jsonlib.Json::Number(color_val, ..)
  assert_eq(color_val, 16711680.0)
  guard! row[3] is @jsonlib.Json::String(user_val)
  assert_eq(user_val, "0")
}
