// tucao XML 适配器测试。
// 样本：线上真实响应（17 条）+ 空池 + 覆盖 mode 0–9/坏字段/空正文/CDATA/实体的合成样本。
// 期望值来源：官网 M_dplayer.min.js（2026-11-15）与官方 APK v2.0.4 的 TucaoDanmukuParser。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = TucaoXmlAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn import_text_pid(text : String, pid : String) -> @v3.DanmakuBundle raise {
  let a = TucaoXmlAdapter::with_player_id(pid)
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn detect_text(text : String) -> Bool {
  let a = TucaoXmlAdapter::new()
  @adapter_api.DanmakuAdapter::detect(a, @utf8.encode(text))
}

///|
fn ext(o : @v3.OriginRecord, payload_type : String) -> Map[String, @json.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
fn text_of(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(s) => s
            @v3.DanmakuContent_Body::Native(b) => {
              let t : String = @utf8.decode(b.clamped_view()) catch { _ => "" }
              t
            }
            _ => ""
          }
        None => ""
      }
    None => ""
  }
}

///|
fn body_of(rec : @v3.DanmakuRecord) -> @v3.DanmakuContent_Body {
  match rec.data {
    Some(d) =>
      match d.content {
        Some(c) => c.body
        None => @v3.DanmakuContent_Body::NotSet
      }
    None => @v3.DanmakuContent_Body::NotSet
  }
}

///|
fn position_of(rec : @v3.DanmakuRecord) -> UInt32? {
  match rec.data {
    Some(d) =>
      match d.time {
        Some(t) => Some(t.position_ms)
        None => None
      }
    None => None
  }
}

///|
fn placement_of(rec : @v3.DanmakuRecord) -> @v3.Placement? {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) => Some(a.placement)
        None => None
      }
    None => None
  }
}

///|
fn size_of(rec : @v3.DanmakuRecord) -> UInt32? {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => f.size_px
            None => None
          }
        None => None
      }
    None => None
  }
}

///|
fn color_of(rec : @v3.DanmakuRecord) -> UInt32? {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) =>
          match a.font {
            Some(f) => f.color_argb
            None => None
          }
        None => None
      }
    None => None
  }
}

///|
fn send_ts_of(rec : @v3.DanmakuRecord) -> (Int64, Int32)? {
  match rec.data {
    Some(d) =>
      match d.send_time {
        Some(ts) => Some((ts.seconds, ts.nanos))
        None => None
      }
    None => None
  }
}

///|
fn tags_of(rec : @v3.DanmakuRecord) -> Array[@v3.Tag] {
  match rec.data {
    Some(d) =>
      match d.classification {
        Some(c) => c.tags
        None => []
      }
    None => []
  }
}

///|
fn origin_of(batch : @v3.DanmakuBundle, record_id : String) -> @v3.OriginRecord {
  for l in batch.origin_links {
    if l.record_id == record_id {
      for att in l.origins {
        for o in batch.origins {
          if o.id == att.origin_id {
            return o
          }
        }
      }
    }
  }
  abort("origin not found: \{record_id}")
}

///|
fn link_of(batch : @v3.DanmakuBundle, record_id : String) -> @v3.OriginLink {
  for l in batch.origin_links {
    if l.record_id == record_id {
      return l
    }
  }
  abort("link not found: \{record_id}")
}

///|
fn loss_paths(batch : @v3.DanmakuBundle) -> Array[String] {
  match batch.preservation {
    Some(p) => p.field_losses.map(l => l.field_path)
    None => []
  }
}

///|
fn note_of(batch : @v3.DanmakuBundle) -> String {
  match batch.preservation {
    Some(p) =>
      match p.note {
        Some(n) => n
        None => ""
      }
    None => ""
  }
}

///|
/// 每条记录重算摘要并验证 validate_record
fn assert_all_valid(batch : @v3.DanmakuBundle) -> Unit raise {
  for r in batch.records {
    assert_eq(@validation.validate_record(r).length(), 0)
    let d = match r.data {
      Some(d) => d
      None => abort("record without data")
    }
    assert_eq(r.content_digest, Some(@digest.semantic_digest(d)))
  }
}

///|
test "detect：真实响应 / 空池通过，bilibili 与 JSON 拒绝" {
  assert_true(detect_text(real_small))
  assert_true(detect_text(real_empty))
  assert_true(detect_text(mixed))
  assert_false(detect_text(bili_like))
  assert_false(detect_text("{\"comments\":[]}"))
  assert_false(detect_text(""))
}

///|
test "导入真实响应：17 条 / 字段映射 / 保真 / 验证全绿" {
  let batch = import_text_pid(real_small, "11-4037020-1-1")
  assert_eq(batch.records.length(), 17)
  assert_eq(batch.origins.length(), 17)
  assert_eq(batch.origin_links.length(), 17)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.weight_signals.length(), 0)
  assert_all_valid(batch)
  // 首条：329.9s / mode 1 / 25 / 白 / 1409441773 / "sf"
  let r0 = batch.records[0]
  assert_eq(text_of(r0), "sf")
  assert_eq(position_of(r0), Some(329900U))
  assert_eq(placement_of(r0), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_eq(size_of(r0), Some(25U))
  assert_eq(color_of(r0), Some(0xFFFFFFFFU))
  assert_eq(send_ts_of(r0), Some((1409441773L, 0)))
  assert_eq(tags_of(r0).length(), 0)
  assert_true(r0.data.unwrap().author is None)
  // 记录 id 唯一
  let ids : Map[String, Unit] = Map([])
  for r in batch.records {
    assert_false(ids.contains(r.id))
    ids[r.id] = ()
  }
  // 附件就是原始字节
  let att = batch.attachments[0]
  assert_eq(att.data, @utf8.encode(real_small))
  assert_eq(
    att.sha256,
    Bytes::from_array(@crypto.sha256(@utf8.encode(real_small))),
  )
}

///|
test "导入真实响应：来源 / 扩展 / 保真等级" {
  let batch = import_text_pid(real_small, "11-4037020-1-1")
  let r0 = batch.records[0]
  let o = origin_of(batch, r0.id)
  assert_eq(@json_ext.origin_platform(batch.origin_metas, o), "tucao")
  assert_eq(@json_ext.origin_format(batch.origin_metas, o), "tucao.xml")
  assert_true(o.source_danmaku is None)
  assert_eq(o.source_author, None)
  match @json_ext.origin_source_media(batch.origin_metas, o) {
    Some(m) => {
      assert_eq(m.platform, "tucao")
      assert_eq(m.media_id, "11-4037020-1-1")
    }
    None => abort("missing source_media")
  }
  let f = @json_ext.origin_fidelity(batch.origin_metas, o).unwrap()
  assert_eq(f.byte_fidelity, @v3.FIDELITY_EXACT_BYTE)
  assert_eq(f.semantic_fidelity, @v3.FIDELITY_EXACT_SEMANTIC)
  // tucao.raw.p 原样
  let raw = ext(o, "tucao.raw")
  assert_eq(@json_ext.jstr(raw, "p"), Some("329.9,1,25,16777215,1409441773"))
  // tucao.doc 记录 playerID 与原始条数
  let doc = ext(o, "tucao.doc")
  assert_eq(@json_ext.jstr(doc, "player_id"), Some("11-4037020-1-1"))
  assert_eq(@json_ext.jint(doc, "raw_count"), Some(17))
  // 全部记录 EXACT_SEMANTIC
  for o in batch.origins {
    assert_eq(
      @json_ext.origin_fidelity(batch.origin_metas, o).unwrap().semantic_fidelity,
      @v3.FIDELITY_EXACT_SEMANTIC,
    )
  }
}

///|
test "记录级 ByteRange 精确指向原始 <d> 元素" {
  let batch = import_text_pid(real_small, "11-4037020-1-1")
  let r0 = batch.records[0]
  let link = link_of(batch, r0.id)
  let loc = link.origins[0].locator.unwrap()
  match loc.locator {
    @v3.RecordLocator_Locator::ByteRange(range) => {
      let bytes = @utf8.encode(real_small)
      let start = range.offset.to_int()
      let end = start + range.length.to_int()
      assert_eq(
        @utf8.decode(bytes.clamped_view()[start:end]),
        "<d p='329.9,1,25,16777215,1409441773'>sf</d>",
      )
    }
    _ => abort("expected ByteRange locator")
  }
}

///|
test "导入空池：0 条但仍保留原始字节" {
  let batch = import_text(real_empty)
  assert_eq(batch.records.length(), 0)
  assert_eq(batch.origins.length(), 0)
  assert_eq(batch.attachments.length(), 1)
  assert_eq(batch.attachments[0].data, @utf8.encode(real_empty))
  assert_eq(loss_paths(batch).length(), 0)
  // 批级 note 仍说明格式口径
  assert_true(note_of(batch).contains("p 恒 5 段"))
}

///|
test "并集 mode 口径：0/1 滚动、2/5 顶、3/4 底、6 L2R、7 高级" {
  let batch = import_text(mixed)
  // 14 条 <d>，其中 1 条空正文被跳过
  assert_eq(batch.records.length(), 13)
  assert_eq(text_of(batch.records[0]), "零号")
  assert_eq(
    placement_of(batch.records[0]),
    Some(@v3.Placement::PLACEMENT_SCROLL_RTL),
  )
  assert_eq(
    placement_of(batch.records[1]),
    Some(@v3.Placement::PLACEMENT_SCROLL_RTL),
  )
  assert_eq(placement_of(batch.records[2]), Some(@v3.Placement::PLACEMENT_TOP))
  assert_eq(
    placement_of(batch.records[3]),
    Some(@v3.Placement::PLACEMENT_BOTTOM),
  )
  assert_eq(
    placement_of(batch.records[4]),
    Some(@v3.Placement::PLACEMENT_BOTTOM),
  )
  assert_eq(placement_of(batch.records[5]), Some(@v3.Placement::PLACEMENT_TOP))
  assert_eq(
    placement_of(batch.records[6]),
    Some(@v3.Placement::PLACEMENT_SCROLL_LTR),
  )
  assert_eq(
    placement_of(batch.records[7]),
    Some(@v3.Placement::PLACEMENT_UNSPECIFIED),
  )
  // mode 7：Native + TAG_ADVANCED
  assert_true(tags_of(batch.records[7]).contains(@v3.Tag::TAG_ADVANCED))
  assert_true(
    match body_of(batch.records[7]) {
      @v3.DanmakuContent_Body::Native(_) => true
      _ => false
    },
  )
  assert_eq(text_of(batch.records[7]), "特殊")
  // 未知 mode 9：滚动 + FieldLoss + PARTIAL
  assert_eq(text_of(batch.records[8]), "未知模式")
  assert_eq(
    placement_of(batch.records[8]),
    Some(@v3.Placement::PLACEMENT_SCROLL_RTL),
  )
  let o8 = origin_of(batch, batch.records[8].id)
  assert_eq(o8.fidelity.unwrap().semantic_fidelity, @v3.FIDELITY_PARTIAL)
}

///|
test "逐字段 FieldLoss：未知 mode / 坏字号 / 越界颜色 / 零发送时间 / 空正文" {
  let batch = import_text(mixed)
  let paths = loss_paths(batch)
  assert_eq(paths.length(), 5)
  assert_true(paths.contains("[8].p[1]"))
  assert_true(paths.contains("[9].p[2]"))
  assert_true(paths.contains("[9].p[3]"))
  assert_true(paths.contains("[9].p[4]"))
  assert_true(paths.contains("[10].text"))
  // 坏字段记录：时间仍在，其余置空
  let bad = batch.records[9]
  assert_eq(text_of(bad), "坏字段")
  assert_eq(position_of(bad), Some(9000U))
  assert_eq(size_of(bad), None)
  assert_eq(color_of(bad), None)
  assert_eq(send_ts_of(bad), None)
  assert_eq(
    origin_of(batch, bad.id).fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
}

///|
test "文本保真：实体解码 / CDATA / NBSP / 额外 p 段" {
  let batch = import_text(mixed)
  assert_eq(text_of(batch.records[1]), "普通 <tag> & amp")
  // CDATA 段（第 11 条 <d>，空正文跳过后索引 11）
  assert_eq(text_of(batch.records[11]), "cdata <text>")
  // 命名实体按语义解码为 NBSP
  assert_eq(text_of(batch.records[12]), "实体\u{00A0}空格")
  // 额外段原值保留在 tucao.raw，并有批级 note
  let o11 = origin_of(batch, batch.records[10].id)
  assert_eq(
    @json_ext.jstr(ext(o11, "tucao.raw"), "p"),
    Some("11,1,25,16777215,1700000011,extra1,extra2"),
  )
  assert_true(note_of(batch).contains("额外段"))
}

///|
test "批级 note 汇总跨生态 mode" {
  let batch = import_text(mixed)
  let note = note_of(batch)
  assert_true(note.contains("跨生态 mode 解释"))
  assert_true(note.contains("mode=2×1"))
  assert_true(note.contains("mode=7×1"))
}

///|
test "p 段缺失：全部字段置空/回退并逐项记录" {
  let batch = import_text(
    "<?xml version=\"1.0\" encoding=\"utf-8\"?><i><d p=''>裸文本</d></i>",
  )
  assert_eq(batch.records.length(), 1)
  let r = batch.records[0]
  assert_eq(text_of(r), "裸文本")
  assert_eq(position_of(r), None)
  assert_eq(placement_of(r), Some(@v3.Placement::PLACEMENT_SCROLL_RTL))
  assert_eq(size_of(r), None)
  assert_eq(color_of(r), None)
  assert_eq(send_ts_of(r), None)
  assert_eq(loss_paths(batch).length(), 5)
  assert_eq(
    origin_of(batch, r.id).fidelity.unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
}

///|
test "未注入 playerID：source_media 为空但仍可导入" {
  let batch = import_text(real_small)
  let o = origin_of(batch, batch.records[0].id)
  assert_true(@json_ext.origin_source_media(batch.origin_metas, o) is None)
  let doc = ext(o, "tucao.doc")
  assert_eq(@json_ext.jstr(doc, "player_id"), Some(""))
}
