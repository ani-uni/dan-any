// 埋堆堆弹幕 JSON 适配器测试。
//
// 样本来源：2026-11-30 实测抓取（mob.mddcloud.com.cn/api/barrage/vodBarrage396.action），
// 23 集 16 811 条中挑选 11 条代表集原样内嵌，详见仓库外
// maiduidui-research/maiduidui-api-research.md。
// 期望值来源：官方 APK 反编译（DanmakuFlameMaster + DanmuMainView/DanmuFactory 的
// createDanmaku(1,...) 唯一调用 + DanmuModel 无位置字段）+ 线上分布统计。

///|
fn det() -> &@identity.RecordIdProvider {
  @identity.DeterministicRecordIdProvider::new(1700000000000L)
}

///|
fn import_text(text : String) -> @v3.DanmakuBundle raise {
  let a = MaiduiduiJsonAdapter::new()
  @adapter_api.DanmakuAdapter::import_bytes(a, @utf8.encode(text), det())
}

///|
fn import_text_media(text : String, media : String) -> @v3.DanmakuBundle raise {
  let a = MaiduiduiJsonAdapter::with_media_id(media)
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
/// 从 origin 取扩展对象
fn ext(o : @v3.OriginRecord, payload_type : String) -> Map[String, @jsonlib.Json] {
  @json_ext.read_ext_object(o, payload_type)
}

///|
/// 按 uuid 找记录
fn by_id(batch : @v3.DanmakuBundle, id : String) -> @v3.DanmakuRecord {
  for r in batch.records {
    if r.id == id {
      return r
    }
  }
  abort("record not found: \{id}")
}

///|
/// 按 uuid 找 origin
fn origin_of(batch : @v3.DanmakuBundle, danmaku_id : String) -> @v3.OriginRecord {
  for o in batch.origins {
    match o.source_danmaku {
      Some(sd) =>
        if sd.id == danmaku_id {
          return o
        }
      None => ()
    }
  }
  abort("origin not found: \{danmaku_id}")
}

///|
fn text_of(rec : @v3.DanmakuRecord) -> String {
  match rec.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(s) => s
            _ => ""
          }
        None => ""
      }
    None => ""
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
fn placement_of_rec(rec : @v3.DanmakuRecord) -> @v3.Placement? {
  match rec.data {
    Some(d) =>
      match d.appearance {
        Some(a) => Some(a.placement)
        None => None
      }
    None => None
  }
}

// ---------------------------------------------------------------------------
// detect / envelope
// ---------------------------------------------------------------------------

///|
test "detect：Raw / Bare / Wrapped 三种 envelope 都命中" {
  let a = MaiduiduiJsonAdapter::new()
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_envelope)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_bare_array)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(real_wrapped)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(minimal_item)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(rich_item)))
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(same_second)))
  // 空桶数组是合法响应（该集无弹幕），必须能打开
  assert_true(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(empty_buckets)))
}

///|
test "detect：其它平台样本不误判" {
  let a = MaiduiduiJsonAdapter::new()
  let others = [
    // hanjutv
    "{\"rescode\":0,\"more\":0,\"danmus\":[{\"did\":1,\"t\":0,\"con\":\"hi\",\"fs\":5,\"sc\":16777215,\"tp\":1}]}",
    // ddplay
    "{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"1.00,1,16777215,[ddplay]\",\"m\":\"hi\"}]}",
    // dplayer
    "{\"code\":0,\"data\":[{\"time\":1.5,\"type\":0,\"color\":16777215,\"author\":\"a\",\"text\":\"hi\"}]}",
    // artplayer
    "{\"time\":1,\"text\":\"hi\",\"color\":\"#fff\",\"mode\":0}",
    // bili xml
    "<?xml version=\"1.0\"?><i><d p=\"1,1,25,16777215,0,0,0,0\">hi</d></i>",
    // animeko
    "{\"danmakuList\":[{\"time\":1,\"text\":\"hi\"}]}",
    // 空文本 / 空对象 / 空数组
    "",
    "{}",
    "[]",
    "not json",
  ]
  for s in others {
    assert_false(@adapter_api.DanmakuAdapter::detect(a, @utf8.encode(s)))
  }
}

// ---------------------------------------------------------------------------
// 导入：字段逐项核对
// ---------------------------------------------------------------------------

///|
test "导入：条目数与记录数一致，id 取 uuid" {
  let batch = import_text(real_envelope)
  assert_eq(11, batch.records.length())
  assert_eq(11, batch.origins.length())
  assert_eq(11, batch.origin_links.length())
  // uuid 是官方稳定 ID
  let r = by_id(batch, "74265743")
  assert_eq("74265743", r.id)
  let o = origin_of(batch, "74265743")
  assert_eq("maiduidui", @json_ext.origin_platform(batch.origin_metas, o))
  assert_eq("maiduidui.json", @json_ext.origin_format(batch.origin_metas, o))
  match o.source_danmaku {
    Some(sd) => assert_eq("74265743", sd.id)
    None => fail("source_danmaku 应当存在")
  }
}

///|
test "导入：times 秒 → position_ms 毫秒" {
  let batch = import_text(real_envelope)
  assert_eq(Some(1000U), position_of(by_id(batch, "74265743")))
  assert_eq(Some(6000U), position_of(by_id(batch, "74231050")))
  assert_eq(Some(12000U), position_of(by_id(batch, "74401300")))
  assert_eq(Some(18000U), position_of(by_id(batch, "74232196")))
  assert_eq(Some(19000U), position_of(by_id(batch, "74229957")))
  assert_eq(Some(47000U), position_of(by_id(batch, "74274823")))
  assert_eq(Some(141000U), position_of(by_id(batch, "74231760")))
  assert_eq(Some(340000U), position_of(by_id(batch, "74269039")))
  assert_eq(Some(760000U), position_of(by_id(batch, "74327847")))
  assert_eq(Some(2166000U), position_of(by_id(batch, "74234038")))
}

///|
test "导入：位置恒为滚动（无位置字段）" {
  let batch = import_text(real_envelope)
  for r in batch.records {
    assert_eq(Some(@v3.Placement::PLACEMENT_SCROLL_RTL), placement_of_rec(r))
  }
}

///|
test "导入：colorList[0] → color_argb（9 种官方配色全覆盖）" {
  let batch = import_text(real_envelope)
  // #ffffff → 0xFFFFFFFF
  assert_eq(Some(4294967295U), color_of(by_id(batch, "74265743")))
  // #49DAFA（渐变首色）→ 0xFF49DAFA = 4283030266
  assert_eq(Some(4283030266U), color_of(by_id(batch, "74231050")))
  // #FD83A9 → 4294804393
  assert_eq(Some(4294804393U), color_of(by_id(batch, "74281016")))
  // #15DE90 → 4279623312
  assert_eq(Some(4279623312U), color_of(by_id(batch, "74232196")))
  // #FFC400 → 4294951936
  assert_eq(Some(4294951936U), color_of(by_id(batch, "74229957")))
  // #8BB8FB → 4287346939
  assert_eq(Some(4287346939U), color_of(by_id(batch, "74274823")))
  // #F6E2BE（渐变首色）→ 4294369982
  assert_eq(Some(4294369982U), color_of(by_id(batch, "74269039")))
  // #C884FE → 4291331326
  assert_eq(Some(4291331326U), color_of(by_id(batch, "74327847")))
  // #FF3E3E → 4294917694
  assert_eq(Some(4294917694U), color_of(by_id(batch, "74234038")))
}

///|
test "导入：colorList 缺失/空时回退 color（FF00AA / #FF00AA / 十进制）" {
  let text = "[{\"uuid\":100,\"content\":\"hex无井号\",\"times\":1,\"color\":\"FF00AA\",\"barrageUuid\":1},{\"uuid\":101,\"content\":\"hex带井号\",\"times\":2,\"color\":\"#FF00AA\",\"barrageUuid\":1},{\"uuid\":102,\"content\":\"十进制数字\",\"times\":3,\"color\":16711850,\"barrageUuid\":1},{\"uuid\":103,\"content\":\"空数组回退\",\"times\":4,\"colorList\":[],\"color\":\"#00FF00\",\"barrageUuid\":1}]"
  let batch = import_text(text)
  assert_eq(4, batch.records.length())
  assert_eq(Some(4294901930U), color_of(by_id(batch, "100")))
  assert_eq(Some(4294901930U), color_of(by_id(batch, "101")))
  assert_eq(Some(4294901930U), color_of(by_id(batch, "102")))
  assert_eq(Some(4278255360U), color_of(by_id(batch, "103")))
  match batch.preservation {
    Some(p) => assert_false(p.field_losses.any(l => l.field_path.contains("color")))
    None => fail("preservation 应当存在")
  }
}

///|
test "导入：裸数组与 barrageList 包装形态显式接受" {
  let bare = import_text(real_bare_array)
  assert_eq(1, bare.records.length())
  assert_eq("1", text_of(by_id(bare, "74265743")))
  let wrapped = import_text(real_wrapped)
  assert_eq(1, wrapped.records.length())
  assert_eq("終於有啦😄", text_of(by_id(wrapped, "74231050")))
}

///|
test "导入：渐变方案 colorList 全数组进 style（不只首色）" {
  let batch = import_text(real_envelope)
  let o9 = origin_of(batch, "74231050")
  let style9 = ext(o9, "maiduidui.style")
  match style9.get("colorList") {
    Some(@jsonlib.Json::Array(a)) => {
      assert_eq(2, a.length())
      assert_eq(@jsonlib.Json::string("#49DAFA"), a[0])
      assert_eq(@jsonlib.Json::string("#ED58FF"), a[1])
    }
    _ => fail("colorList 应当保留全数组")
  }
  // barrageUuid 是配色方案 ID，进 style
  match style9.get("barrageUuid") {
    Some(@jsonlib.Json::Number(n, ..)) => assert_eq(9L, n.to_int64())
    _ => fail("barrageUuid 应当在 style")
  }
}

///|
test "导入：渐变进标准 TextGradient（不再记 FieldLoss）" {
  let batch = import_text(real_envelope)
  let mut grad_count = 0
  for r in batch.records {
    match r.data.unwrap().appearance.unwrap().font.unwrap().gradient {
      Some(g) => {
        grad_count += 1
        assert_true(g.stops.length() >= 2)
      }
      None => ()
    }
  }
  assert_true(grad_count >= 2)
  let losses = batch.preservation.unwrap().field_losses
  assert_false(losses.any(l => l.field_path.contains("colorList")))
}

///|
test "导入：单色方案不记渐变损失" {
  let batch = import_text(real_envelope)
  match batch.preservation {
    Some(p) => {
      // 单色记录不应产生 colorList 损失
      for l in p.field_losses {
        if l.field_path.contains("colorList") {
          assert_true(l.reason.contains("长度 2"))
        }
      }
    }
    None => fail("preservation 应当存在")
  }
}

///|
test "导入：表情弹幕 content 保留 $$TOKEN$$ 原样" {
  let batch = import_text(real_envelope)
  assert_eq("$$DGL$$$$DGL$$", text_of(by_id(batch, "74401300")))
  assert_eq("$$JDW$$", text_of(by_id(batch, "74269039")))
  // 图文混排样本（真实数据里 984 条）
  let mixed = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":5,\"barrageList\":[{\"uuid\":9,\"content\":\"结局吾好烂微$$XPF$$\",\"times\":5,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1,\"isBarrageEmoji\":1,\"emojiUuidList\":[5]}]}]}",
  )
  assert_eq("结局吾好烂微$$XPF$$", text_of(by_id(mixed, "9")))
}

///|
test "导入：emojiUuidList 原值进 emoji 载荷（token↔ID 非双射，不建语义）" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "74401300")
  let emoji = ext(o, "maiduidui.emoji")
  match emoji.get("emojiUuidList") {
    Some(@jsonlib.Json::Array(a)) => {
      assert_eq(2, a.length())
      match a[0] {
        @jsonlib.Json::Number(n, ..) => assert_eq(16.0, n)
        _ => fail("emojiUuidList[0] 应当是数字")
      }
      match a[1] {
        @jsonlib.Json::Number(n, ..) => assert_eq(16.0, n)
        _ => fail("emojiUuidList[1] 应当是数字")
      }
    }
    _ => fail("emojiUuidList 应当保留")
  }
  match emoji.get("isBarrageEmoji") {
    Some(@jsonlib.Json::Number(n, ..)) => assert_eq(1L, n.to_int64())
    _ => fail("isBarrageEmoji 应当在 emoji 载荷")
  }
}

///|
test "导入：likeNum / unLikeNum 进 signals，不发 WeightSignal" {
  let batch = import_text(real_envelope)
  assert_eq(0, batch.weight_signals.length())
  let o = origin_of(batch, "74231760")
  let sig = ext(o, "maiduidui.signals")
  match sig.get("likeNum") {
    Some(@jsonlib.Json::Number(n, ..)) => assert_eq(12L, n.to_int64())
    _ => fail("likeNum 应当在 signals")
  }
  let o2 = origin_of(batch, "74234038")
  let sig2 = ext(o2, "maiduidui.signals")
  match sig2.get("unLikeNum") {
    Some(@jsonlib.Json::Number(n, ..)) => assert_eq(1L, n.to_int64())
    _ => fail("unLikeNum 应当在 signals")
  }
}

///|
test "导入：memberUuid → author.id（Identifier 带 platform domain）" {
  let batch = import_text(real_envelope)
  let r = by_id(batch, "74265743")
  match r.data {
    Some(d) =>
      match d.author {
        Some(au) =>
          match au.id {
            Some(id) => {
              assert_eq("maiduidui", id.domain)
              assert_eq("18f80288c9414dd4bfa5eca71e291fe5", id.id)
            }
            None => fail("author.id 应当存在")
          }
        None => fail("author 应当存在")
      }
    None => fail("data 应当存在")
  }
}

///|
test "导入：role* 恒空 → 不进 role 载荷、author 不伪造 name" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "74265743")
  let role = ext(o, "maiduidui.role")
  assert_eq(0, role.length())
  // 空串进 raw（官方确实发了空串）
  let raw = ext(o, "maiduidui.raw")
  assert_true(raw.contains("roleUuid"))
  assert_true(raw.contains("roleName"))
  assert_true(raw.contains("roleImage"))
}

///|
test "导入：color 弃用字段一律进 raw（不进 style）" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "74231050")
  let raw = ext(o, "maiduidui.raw")
  match raw.get("color") {
    Some(@jsonlib.Json::String(s)) => assert_eq("#FFFFFF", s)
    _ => fail("color 应当在 raw")
  }
  let style = ext(o, "maiduidui.style")
  assert_false(style.contains("color"))
}

///|
test "导入：不置 send_time（格式无时间戳字段）" {
  let batch = import_text(real_envelope)
  for r in batch.records {
    match r.data {
      Some(d) => assert_true(d.send_time is None)
      None => ()
    }
  }
}

///|
test "导入：不发 size_px / opacity（客户端本地设置）" {
  let batch = import_text(real_envelope)
  for r in batch.records {
    match r.data {
      Some(d) =>
        match d.appearance {
          Some(a) =>
            match a.font {
              Some(f) => {
                assert_true(f.size_px is None)
                assert_true(f.opacity is None)
              }
              None => fail("font 应当存在")
            }
          None => fail("appearance 应当存在")
        }
      None => ()
    }
  }
}

///|
test "导入：不建 Tag" {
  let batch = import_text(real_envelope)
  for r in batch.records {
    match r.data {
      Some(d) =>
        match d.classification {
          Some(c) => assert_eq(0, c.tags.length())
          None => fail("classification 应当存在")
        }
      None => ()
    }
  }
}

///|
test "导入：同一秒两条都保留" {
  let batch = import_text(same_second)
  assert_eq(2, batch.records.length())
  assert_eq(Some(12000U), position_of(by_id(batch, "74401300")))
  assert_eq(Some(12000U), position_of(by_id(batch, "74281016")))
}

///|
test "导入：空桶数组 → 0 条记录（合法响应）" {
  let batch = import_text(empty_buckets)
  assert_eq(0, batch.records.length())
  assert_eq(0, batch.origins.length())
}

///|
test "导入：桶重叠时按 uuid 去重" {
  // 同一 uuid 出现在两个桶（60 秒步进会重叠 4 个桶的真实情形）
  let dup = "{\"msgType\":0,\"data\":[{\"times\":56,\"barrageList\":[{\"uuid\":777,\"content\":\"dup\",\"times\":56,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]},{\"times\":57,\"barrageList\":[{\"uuid\":777,\"content\":\"dup\",\"times\":56,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}"
  let batch = import_text(dup)
  assert_eq(1, batch.records.length())
}

// ---------------------------------------------------------------------------
// 导入边界
// ---------------------------------------------------------------------------

///|
test "导入边界：空文本跳过 + FieldLoss" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1},{\"uuid\":2,\"content\":\"ok\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}",
  )
  assert_eq(1, batch.records.length())
  assert_eq("ok", text_of(by_id(batch, "2")))
  match batch.preservation {
    Some(p) => assert_true(p.field_losses.any(l => l.reason.contains("空文本")))
    None => fail("preservation 应当存在")
  }
}

///|
test "导入边界：纯空白内容跳过" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"   \",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}",
  )
  assert_eq(0, batch.records.length())
}

///|
test "导入边界：非对象元素跳过 + FieldLoss" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[123,{\"uuid\":2,\"content\":\"ok\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}",
  )
  assert_eq(1, batch.records.length())
  match batch.preservation {
    Some(p) => assert_true(p.field_losses.any(l => l.reason.contains("非对象")))
    None => fail("preservation 应当存在")
  }
}

///|
test "导入边界：负数 times 置空 + FieldLoss" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":-5,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":-5,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}",
  )
  assert_eq(None, position_of(by_id(batch, "1")))
  match batch.preservation {
    Some(p) => assert_true(p.field_losses.any(l => l.field_path.contains("times")))
    None => fail("preservation 应当存在")
  }
}

///|
test "导入边界：缺 times 置空 + FieldLoss" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}",
  )
  assert_eq(None, position_of(by_id(batch, "1")))
}

///|
test "导入边界：非法 hex 首色不置色 + FieldLoss" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":1,\"colorList\":[\"#GGGGGG\"],\"barrageUuid\":1}]}]}",
  )
  assert_eq(None, color_of(by_id(batch, "1")))
  match batch.preservation {
    Some(p) => assert_true(p.field_losses.any(l => l.field_path.contains("colorList")))
    None => fail("preservation 应当存在")
  }
}

///|
test "导入边界：colorList 非数组 → raw，不崩" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":1,\"colorList\":\"abc\",\"barrageUuid\":1}]}]}",
  )
  assert_eq(None, color_of(by_id(batch, "1")))
  let raw = ext(origin_of(batch, "1"), "maiduidui.raw")
  match raw.get("colorList") {
    Some(@jsonlib.Json::String(s)) => assert_eq("abc", s)
    _ => fail("非法 colorList 应当在 raw")
  }
}

///|
test "导入边界：barrageUuid 越界 → raw" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":99}]}]}",
  )
  let raw = ext(origin_of(batch, "1"), "maiduidui.raw")
  assert_true(raw.contains("barrageUuid"))
  let style = ext(origin_of(batch, "1"), "maiduidui.style")
  assert_false(style.contains("barrageUuid"))
}

///|
test "导入边界：isBarrageEmoji 非 0/1 → raw" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1,\"isBarrageEmoji\":7}]}]}",
  )
  let raw = ext(origin_of(batch, "1"), "maiduidui.raw")
  assert_true(raw.contains("isBarrageEmoji"))
}

///|
test "导入边界：缺 uuid → Provider 生成 id，origin 不坍缩" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"content\":\"a\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1},{\"content\":\"b\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1}]}]}",
  )
  assert_eq(2, batch.records.length())
  assert_true(batch.records[0].id != batch.records[1].id)
  assert_true(batch.origins[0].id != batch.origins[1].id)
}

///|
test "导入边界：未知键回放到 raw（不静默丢字段）" {
  let batch = import_text(
    "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1,\"futureField\":\"v\"}]}]}",
  )
  let raw = ext(origin_of(batch, "1"), "maiduidui.raw")
  match raw.get("futureField") {
    Some(@jsonlib.Json::String(s)) => assert_eq("v", s)
    _ => fail("未知键应当回放")
  }
}

///|
test "导入边界：非法输入抛 UnsupportedFormat" {
  for s in ["", "not json", "{}", "[]"] {
    match try_import(s) {
      Ok(_) => fail("\{s} 应当拒绝")
      Err(e) =>
        match e {
          @adapter_api.AdapterError::UnsupportedFormat => ()
          _ => fail("应当是 UnsupportedFormat")
        }
    }
  }
}

// ---------------------------------------------------------------------------
// 导出
// ---------------------------------------------------------------------------

///|
test "导出：官方形态（msgType/msg/data[].times/barrageList）" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(real_envelope)
  let out = @adapter_api.DanmakuTransformer::export_bytes(a, batch)
  let text = @utf8.decode(out)
  assert_true(text.has_prefix("{\"msgType\":0,\"msg\":\"操作成功\",\"data\":["))
  assert_true(text.contains("\"barrageList\":["))
  // 桶按时间升序
  let i1 = text.find("\"times\":1,").unwrap_or(-1)
  let i2166 = text.find("\"times\":2166,").unwrap_or(-1)
  assert_true(i1 >= 0)
  assert_true(i2166 > i1)
}

///|
test "导出：原生记录不含 dan_any 载体" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(real_envelope)
  let text = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_false(text.contains("dan_any"))
}

///|
test "导出：三次导出字节完全一致（幂等）" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(real_envelope)
  let b1 = @adapter_api.DanmakuTransformer::export_bytes(a, batch)
  let b2 = @adapter_api.DanmakuTransformer::export_bytes(a, batch)
  let b3 = @adapter_api.DanmakuTransformer::export_bytes(a, batch)
  assert_eq(b1, b2)
  assert_eq(b2, b3)
}

///|
test "导出 → 重导入 → 再导出：字节稳定" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(real_envelope)
  let b1 = @adapter_api.DanmakuTransformer::export_bytes(a, batch)
  let batch2 = import_text(@utf8.decode(b1))
  let b2 = @adapter_api.DanmakuTransformer::export_bytes(a, batch2)
  assert_eq(b1, b2)
}

///|
test "导出：渐变方案 colorList 双色完整回放" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(real_envelope)
  let text = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_true(text.contains("\"colorList\":[\"#49DAFA\",\"#ED58FF\"]"))
  assert_true(text.contains("\"colorList\":[\"#F6E2BE\",\"#D5AD6E\"]"))
}

///|
test "导出：color 弃用字段原值回放（#FFFFFF 大写不被改写）" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(real_envelope)
  let text = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  // barrageUuid=9 的记录官方发的是大写 #FFFFFF 占位
  assert_true(text.contains("\"color\":\"#FFFFFF\""))
  // barrageUuid=1 的记录官方发的是小写 #ffffff
  assert_true(text.contains("\"color\":\"#ffffff\""))
}

///|
test "导出：emojiUuidList 与 isBarrageEmoji 原值回放" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(real_envelope)
  let text = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_true(text.contains("\"emojiUuidList\":[16,16]"))
  assert_true(text.contains("\"emojiUuidList\":[15]"))
  assert_true(text.contains("\"isBarrageEmoji\":1"))
}

///|
test "导出：times 整秒回放（不出现小数）" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(real_envelope)
  let text = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_false(text.contains("\"times\":1.0"))
  assert_false(text.contains("\"times\":2166.0"))
}

///|
test "导出：空 batch → 空 data 数组" {
  let a = MaiduiduiJsonTransformer::new()
  let batch = import_text(empty_buckets)
  let text = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(a, batch))
  assert_eq("{\"msgType\":0,\"msg\":\"操作成功\",\"data\":[]}", text)
}

// ---------------------------------------------------------------------------
// 反向转换器
// ---------------------------------------------------------------------------

///|
test "反向：跨格式记录内嵌 dan_any，重导入无损还原" {
  let a = MaiduiduiJsonTransformer::new()
  // 构造一条没有 maiduidui 来源的记录
  let rec : @v3.DanmakuRecord = {
    id: "foreign-1",
    data: Some({
      time: Some({ position_ms: 5000U, duration_ms: None }),
      author: None,
      classification: Some({ tags: [] }),
      appearance: Some({
        placement: @v3.Placement::PLACEMENT_TOP,
        font: Some({
          size_px: Some(25U),
          color_argb: Some(4294901760U),
          opacity: Some(80U),
          gradient: None, bold: Some(true),
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text("跨格式") }),
      send_time: None,
    }),
    content_digest: Some(@digest.semantic_digest({
      time: Some({ position_ms: 5000U, duration_ms: None }),
      author: None,
      classification: Some({ tags: [] }),
      appearance: Some({
        placement: @v3.Placement::PLACEMENT_TOP,
        font: Some({
          size_px: Some(25U),
          color_argb: Some(4294901760U),
          opacity: Some(80U),
          gradient: None, bold: Some(true),
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text("跨格式") }),
      send_time: None,
    })),
  }
  let batch : @v3.DanmakuBundle = {
    records: [rec],
    origins: [],
    origin_links: [],
    attachments: [],
    header: None,
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = @adapter_api.DanmakuTransformer::export_bytes(a, batch)
  let text = @utf8.decode(out)
  assert_true(text.contains("dan_any"))
  // 重导入应还原
  let back = import_text(text)
  assert_eq(1, back.records.length())
  assert_eq("foreign-1", back.records[0].id)
  assert_eq(Some(5000U), position_of(back.records[0]))
  assert_eq(Some(4294901760U), color_of(back.records[0]))
  assert_eq(Some(@v3.Placement::PLACEMENT_TOP), placement_of_rec(back.records[0]))
  assert_eq("跨格式", text_of(back.records[0]))
}

///|
test "反向：lossy 标记重导入抛 LossyReimportRejected" {
  let a = MaiduiduiJsonTransformer::with_options(
    @adapter_api.ExportEmbedPolicy::Lossy,
  )
  let batch = import_text(real_envelope)
  // 去掉来源，使记录走 Foreign 载体路径
  let foreign : @v3.DanmakuBundle = {
    records: batch.records,
    origins: [],
    origin_links: [],
    attachments: batch.attachments,
    header: None,
    preservation: batch.preservation,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    origin_metas: [],
  }
  let out = @adapter_api.DanmakuTransformer::export_bytes(a, foreign)
  let text = @utf8.decode(out)
  assert_true(text.contains("\"lossy\""))
  match try_import(text) {
    Ok(_) => fail("lossy 产物应当拒绝重导入")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::LossyReimportRejected(_) => ()
        _ => fail("应当是 LossyReimportRejected")
      }
  }
}

///|
test "反向：dan_any 非字符串抛 MalformedInput" {
  let text = "{\"msgType\":0,\"data\":[{\"times\":1,\"barrageList\":[{\"uuid\":1,\"content\":\"x\",\"times\":1,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1,\"dan_any\":123}]}]}"
  match try_import(text) {
    Ok(_) => fail("dan_any 非字符串应当拒绝")
    Err(e) =>
      match e {
        @adapter_api.AdapterError::MalformedInput(_) => ()
        _ => fail("应当是 MalformedInput")
      }
  }
}

// ---------------------------------------------------------------------------
// 保真度
// ---------------------------------------------------------------------------

///|
test "保真度：单色记录 EXACT_SEMANTIC + EXACT_BYTE" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "74265743")
  match @json_ext.origin_fidelity(batch.origin_metas, o) {
    Some(f) => {
      assert_eq(@v3.Fidelity::FIDELITY_EXACT_BYTE, f.byte_fidelity)
      assert_eq(@v3.Fidelity::FIDELITY_EXACT_SEMANTIC, f.semantic_fidelity)
    }
    None => fail("fidelity 应当存在")
  }
}

///|
test "保真度：渐变记录 EXACT_SEMANTIC（标准 TextGradient 完整承载）" {
  let batch = import_text(real_envelope)
  let o = origin_of(batch, "74231050")
  match @json_ext.origin_fidelity(batch.origin_metas, o) {
    Some(f) => {
      assert_eq(@v3.Fidelity::FIDELITY_EXACT_BYTE, f.byte_fidelity)
      assert_eq(@v3.Fidelity::FIDELITY_EXACT_SEMANTIC, f.semantic_fidelity)
    }
    None => fail("fidelity 应当存在")
  }
}

///|
test "保真度：原始字节整块内嵌" {
  let batch = import_text(real_envelope)
  assert_eq(1, batch.attachments.length())
  assert_eq(@utf8.encode(real_envelope), batch.attachments[0].data)
}

///|
test "notes 说明位置恒滚动与不发 size_px/opacity" {
  let batch = import_text(real_envelope)
  match batch.preservation {
    Some(p) =>
      match p.note {
        Some(n) => {
          assert_true(n.contains("SCROLL_RTL"))
          assert_true(n.contains("size_px"))
          assert_true(n.contains("opacity"))
          assert_true(n.contains("WeightSignal"))
          assert_true(n.contains("barrageUuid"))
        }
        None => fail("note 应当存在")
      }
    None => fail("preservation 应当存在")
  }
}

///|
test "media_id 注入后进 source_media" {
  let batch = import_text_media(real_envelope, "48b7f628dda211f19088b8cef6207764")
  let o = origin_of(batch, "74265743")
  match @json_ext.origin_source_media(batch.origin_metas, o) {
    Some(m) => {
      assert_eq("maiduidui", m.platform)
      assert_eq("48b7f628dda211f19088b8cef6207764", m.media_id)
    }
    None => fail("source_media 应当存在")
  }
}
