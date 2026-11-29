// attr 位提取测试：样本来自
// - bilibili-API-collect issue #1347（创作中心位号字符串，2025-07~10 观察）
// - 2026-11-28 wire 实测（seg1/view/BAS 专包）
// - web 播放器源码消费点（core.d166dff4 / npd.491 parseAttr）

///|
/// 已知(旧)三定义：位1保护 位2直播 位3高赞（issue #1347 修正方案 + v2 DMAttrUtils）
test "已知三定义 bit0/1/2" {
  let a = parse_creator_attr("1")
  assert_true(a.protect)
  assert_false(a.from_live)
  assert_false(a.high_like)
  assert_eq(a.raw, 1)
  let b = parse_creator_attr("2")
  assert_true(b.from_live)
  let c = parse_creator_attr("3")
  assert_true(c.high_like)
  // wire 直取值同构
  assert_true(AttrBits::from_raw(4).high_like)
  assert_true(AttrBits::from_raw(5).high_like && AttrBits::from_raw(5).protect)
}

///|
/// issue #1347 样本："1,21" = 0b100000000000000000001（保护 + bit20）
test "issue 样本 1,21" {
  let a = parse_creator_attr("1,21")
  assert_true(a.protect)
  assert_true(a.live_to_vod)
  assert_eq(a.raw, 1048577)
  assert_false(a.has_unknown())
}

///|
/// issue #1347 样本："21"（仅 bit20；2026 wire 上新弹幕近乎全量形态）
test "issue 样本 21" {
  let a = parse_creator_attr("21")
  assert_true(a.live_to_vod)
  assert_eq(a.raw, 1048576)
  // bit20 不参与 tag 投影（防全量置位污染）
  assert_eq(a.to_v3_tags().length(), 0)
}

///|
/// issue #1347 样本："11,13,21" = 0b100000001010000000000（UP弹幕 bit10/12 + bit20）
test "issue 样本 11,13,21" {
  let a = parse_creator_attr("11,13,21")
  assert_true(a.up_marked)
  assert_true(a.live_to_vod)
  assert_false(a.protect)
  assert_eq(a.raw, 1053696)
}

///|
/// 播放器消费点：isMine = !!(attr>>18&1)（core.d166dff4 / npd.779 / npd.491）
test "bit18 自己发的" {
  let a = AttrBits::from_raw(262144)
  assert_true(a.is_mine)
  assert_eq(a.to_v3_tags().length(), 0)
}

///|
/// bit19 双语义：bilby 指令弹幕标记(0x80000, pool=3) / #1347 社区观察"刷屏"
test "bit19 指令弹幕 → TAG_INTERACTIVE" {
  let a = AttrBits::from_raw(524288)
  assert_true(a.cmd_flood)
  let tags = a.to_v3_tags()
  assert_eq(tags.length(), 1)
  assert_eq(tags[0], @v3.Tag::TAG_INTERACTIVE)
}

///|
/// 播放器 parseAttr：isHighLike=!!(4&attr)——高赞不产 tag（WeightSignal 输入）
test "bit2 高赞无 tag" {
  let a = AttrBits::from_raw(4)
  assert_true(a.high_like)
  assert_eq(a.to_v3_tags().length(), 0)
}

///|
/// 表情弹幕位（位号9，社区观察：前方高能/ohhhh）
test "bit8 表情弹幕" {
  let a = parse_creator_attr("9")
  assert_true(a.emoticon)
  assert_eq(a.raw, 256)
}

///|
/// wire 实测：旧包 attr=65/69 携带未命名 bit6；必须进 unknown 且保真可查
test "未命名位进 unknown_bits" {
  let a = AttrBits::from_raw(65)
  assert_true(a.protect)
  assert_eq(a.unknown_bits, [6])
  assert_true(a.has_unknown())
  let b = AttrBits::from_raw(69)
  assert_true(b.protect && b.high_like)
  assert_eq(b.unknown_bits, [6])
  // 位号字符串保留未知位（往返不丢）
  assert_eq(a.to_creator_attr_string(), "1,7")
}

///|
/// 播放器 LiveToVodDanmaku 合成值：attr=1048576 + weight=11（core.d166dff4）
test "直播转点播合成形态" {
  let a = AttrBits::from_raw(1048576)
  assert_true(a.live_to_vod)
  assert_false(a.from_live)
  assert_eq(a.to_v3_tags().length(), 0)
}

///|
/// v2 up.ts 换算一致性：bin |= 1<<(位号-1)；"1,13,21" → protect+UP+live_to_vod
test "创作中心位号换算与 v2 一致" {
  // v2: "1,13,21" → 1 | (1<<12) | (1<<20)
  let a = parse_creator_attr("1,13,21")
  assert_eq(a.raw, 1 | 4096 | 1048576)
  assert_true(a.protect && a.up_marked && a.live_to_vod)
  assert_eq(a.to_creator_attr_string(), "1,13,21")
}

///|
/// 位号字符串往返（含未知位）
test "位号往返无损" {
  assert_true(parse_creator_attr_lossless("1,21"))
  assert_true(parse_creator_attr_lossless("11,13,21"))
  assert_true(parse_creator_attr_lossless("9"))
  assert_true(parse_creator_attr_lossless("7,19"))
}

///|
/// 脏数据容错：空串/空白/非数字段跳过；0 与超界位号跳过
test "脏数据容错" {
  let a = parse_creator_attr("")
  assert_eq(a.raw, 0)
  let b = parse_creator_attr("abc,2")
  assert_true(b.from_live)
  assert_eq(b.raw, 2)
  let c = parse_creator_attr(" 3 , 0 , 33 , x ")
  assert_true(c.high_like)
  assert_eq(c.raw, 4)
}

///|
/// 全保护+直播+高赞组合的 tag 投影（三段规则标准投影）
test "组合位 tag 投影" {
  let a = AttrBits::from_raw(7)
  assert_true(a.protect && a.from_live && a.high_like)
  let tags = a.to_v3_tags()
  assert_eq(tags.length(), 2)
  assert_eq(tags[0], @v3.Tag::TAG_PROTECTED)
  assert_eq(tags[1], @v3.Tag::TAG_FROM_LIVE)
}
