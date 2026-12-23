///|
/// 按 payload_type 取扩展
fn find_ext(
  exts : Array[@v3.ExtensionPayload],
  payload_type : String,
) -> @v3.ExtensionPayload? {
  for e in exts {
    if e.payload_type == payload_type {
      return Some(e)
    }
  }
  None
}

///|
/// 线上真实片段（tvid=1078946400 第 1 段，2026-11-29 抓取）：
/// 特效弹幕（specialEffectType=2）+ 回复弹幕（parentId≠0）+ 含 emoji 数字实体的普通弹幕。
const REAL_SNIPPET : String =
  #|<?xml version="1.0" encoding="UTF-8"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo>
  #|<contentId>1673267321416000169</contentId>
  #|<content>骨灰盒</content>
  #|<parentId>0</parentId>
  #|<showTime>3</showTime>
  #|<font>14</font>
  #|<color>d8b67e</color>
  #|<opacity>5</opacity>
  #|<position>0</position>
  #|<background>0</background>
  #|<variableEffectId>0</variableEffectId>
  #|<isReply>null</isReply>
  #|<likeCount>223</likeCount>
  #|<plusCount>0</plusCount>
  #|<dissCount>7</dissCount>
  #|<isShowLike>false</isShowLike>
  #|<isShowLikeTest>false</isShowLikeTest>
  #|<isShowReplyFlag>false</isShowReplyFlag>
  #|<replyCnt>1</replyCnt>
  #|<userInfo>
  #|<senderAvatar>https://img7.iqiyipic.com/passport/20180311/63/15/passport_1459943398_151904324173458_50_50.jpg</senderAvatar>
  #|<uid>1459943398</uid>
  #|<udid>null</udid>
  #|<name>爱吃甜食de相里嘉勋</name>
  #|</userInfo>
  #|<contentType>0</contentType>
  #|<subType>0</subType>
  #|<src>0</src>
  #|<spoiler>false</spoiler>
  #|<halfScreenShow>1</halfScreenShow>
  #|<scoreLevel>3</scoreLevel>
  #|<emotionType>1</emotionType>
  #|<specialEffectType>3</specialEffectType>
  #|<imageEmotionType>0</imageEmotionType>
  #|</bulletInfo><bulletInfo>
  #|<contentId>1634445501957002332</contentId>
  #|<content>哦明白蛇传奇</content>
  #|<parentId>1625811421404009979</parentId>
  #|<showTime>2</showTime>
  #|<font>0</font>
  #|<color>FFFFFF</color>
  #|<opacity>0</opacity>
  #|<position>0</position>
  #|<background>0</background>
  #|<variableEffectId>0</variableEffectId>
  #|<isReply>null</isReply>
  #|<likeCount>0</likeCount>
  #|<plusCount>0</plusCount>
  #|<dissCount>0</dissCount>
  #|<isShowLike>false</isShowLike>
  #|<isShowLikeTest>false</isShowLikeTest>
  #|<isShowReplyFlag>false</isShowReplyFlag>
  #|<replyCnt>0</replyCnt>
  #|<userInfo>
  #|<senderAvatar>https://img7.iqiyipic.com/passport/20181106/76/63/passport_1509834930_154147334514474_50_50.jpg</senderAvatar>
  #|<uid>1509834930</uid>
  #|<udid>null</udid>
  #|<name>牵着狗狗溜猪猪</name>
  #|</userInfo>
  #|<contentType>0</contentType>
  #|<subType>0</subType>
  #|<src>0</src>
  #|<spoiler>false</spoiler>
  #|<halfScreenShow>1</halfScreenShow>
  #|<scoreLevel>3</scoreLevel>
  #|<emotionType>0</emotionType>
  #|<imageEmotionType>0</imageEmotionType>
  #|</bulletInfo><bulletInfo>
  #|<contentId>1623406652533003088</contentId>
  #|<content>终于来了</content>
  #|<parentId>0</parentId>
  #|<showTime>4</showTime>
  #|<font>14</font>
  #|<color>ffffff</color>
  #|<opacity>5</opacity>
  #|<position>0</position>
  #|<background>0</background>
  #|<variableEffectId>0</variableEffectId>
  #|<isReply>null</isReply>
  #|<likeCount>1</likeCount>
  #|<plusCount>0</plusCount>
  #|<dissCount>0</dissCount>
  #|<isShowLike>false</isShowLike>
  #|<isShowLikeTest>false</isShowLikeTest>
  #|<isShowReplyFlag>false</isShowReplyFlag>
  #|<replyCnt>0</replyCnt>
  #|<userInfo>
  #|<senderAvatar>https://img7.iqiyipic.com/passport/20191104/69/13/passport_1644347410_157284338369497_50_50.jpg</senderAvatar>
  #|<uid>1644347410</uid>
  #|<udid>null</udid>
  #|<name>詹詹自喜&#128514;</name>
  #|</userInfo>
  #|<contentType>0</contentType>
  #|<subType>0</subType>
  #|<src>0</src>
  #|<spoiler>false</spoiler>
  #|<halfScreenShow>1</halfScreenShow>
  #|<scoreLevel>3</scoreLevel>
  #|<emotionType>0</emotionType>
  #|<imageEmotionType>0</imageEmotionType>
  #|</bulletInfo></list></entry></data><sum>3</sum><validSum>3</validSum><duration>6779</duration><ts>2026-10-24 19:23:01</ts><makeVersion>106</makeVersion></danmu>

// iqiyi-xml adapter / transformer 测试（含真实线上样本回归）。

///|
const SAMPLE_XML : String =
  #|<?xml version="1.0" encoding="UTF-8"?><danmu>
  #|<code>A00000</code>
  #|<data>
  #|<entry>
  #|<int>1</int>
  #|<list>
  #|<bulletInfo>
  #|<contentId>1626608551914007805</contentId>
  #|<content>嗯这不是蓝精灵吗</content>
  #|<parentId>0</parentId>
  #|<showTime>1</showTime>
  #|<font>14</font>
  #|<color>ffffff</color>
  #|<opacity>5</opacity>
  #|<position>0</position>
  #|<background>0</background>
  #|<variableEffectId>0</variableEffectId>
  #|<isReply>null</isReply>
  #|<likeCount>2</likeCount>
  #|<plusCount>0</plusCount>
  #|<dissCount>0</dissCount>
  #|<isShowLike>false</isShowLike>
  #|<isShowLikeTest>false</isShowLikeTest>
  #|<isShowReplyFlag>false</isShowReplyFlag>
  #|<replyCnt>0</replyCnt>
  #|<userInfo>
  #|<senderAvatar>https://www.iqiyipic.com/common/fix/headicons/male-50.png</senderAvatar>
  #|<uid>1118164943387893</uid>
  #|<udid>null</udid>
  #|<name>八月初一十五</name>
  #|</userInfo>
  #|<contentType>0</contentType>
  #|<subType>0</subType>
  #|<src>0</src>
  #|<spoiler>false</spoiler>
  #|<halfScreenShow>1</halfScreenShow>
  #|<scoreLevel>3</scoreLevel>
  #|<emotionType>1</emotionType>
  #|<imageEmotionType>0</imageEmotionType>
  #|</bulletInfo>
  #|<bulletInfo>
  #|<contentId>1623406878219002263</contentId>
  #|<content>好看嘛姐妹们&#127752;</content>
  #|<parentId>0</parentId>
  #|<showTime>1</showTime>
  #|<font>14</font>
  #|<color>00ff10</color>
  #|<opacity>5</opacity>
  #|<position>0</position>
  #|<background>0</background>
  #|<variableEffectId>0</variableEffectId>
  #|<isReply>null</isReply>
  #|<likeCount>47</likeCount>
  #|<plusCount>0</plusCount>
  #|<dissCount>9</dissCount>
  #|<isShowLike>false</isShowLike>
  #|<isShowLikeTest>false</isShowLikeTest>
  #|<isShowReplyFlag>false</isShowReplyFlag>
  #|<replyCnt>4</replyCnt>
  #|<userInfo>
  #|<senderAvatar>https://www.iqiyipic.com/common/fix/headicons/male-130.png</senderAvatar>
  #|<uid>1059361036186391</uid>
  #|<udid>null</udid>
  #|<name>未知用户</name>
  #|</userInfo>
  #|<contentType>0</contentType>
  #|<subType>0</subType>
  #|<src>0</src>
  #|<spoiler>false</spoiler>
  #|<halfScreenShow>1</halfScreenShow>
  #|<scoreLevel>3</scoreLevel>
  #|<emotionType>0</emotionType>
  #|<imageEmotionType>0</imageEmotionType>
  #|</bulletInfo>
  #|</list>
  #|</entry>
  #|</data>
  #|<sum>2</sum><validSum>2</validSum><duration>6779</duration>
  #|<ts>2026-10-24 19:23:01</ts><makeVersion>106</makeVersion>
  #|</danmu>

///|
/// position/contentType 不一致 + 特效 + 回复 的构造样本
const EDGE_XML : String =
  #|<?xml version="1.0" encoding="UTF-8"?><danmu><code>A00000</code><data><entry><int>1</int><list>
  #|<bulletInfo><contentId>1626608551914007805</contentId><content>顶部弹幕</content><parentId>0</parentId>
  #|<showTime>10</showTime><font>20</font><color>FFFFFF</color><opacity>1</opacity>
  #|<position>0</position><background>0</background><contentType>100</contentType>
  #|<likeCount>1</likeCount><plusCount>0</plusCount><dissCount>0</dissCount>
  #|<userInfo><senderAvatar></senderAvatar><uid>42</uid><udid>null</udid><name>u42</name></userInfo>
  #|<subType>0</subType><src>0</src><spoiler>false</spoiler><halfScreenShow>1</halfScreenShow>
  #|<scoreLevel>1</scoreLevel><emotionType>0</emotionType><imageEmotionType>0</imageEmotionType></bulletInfo>
  #|<bulletInfo><contentId>1626608551914007806</contentId><content>[特效]</content><parentId>1626608551914007805</parentId>
  #|<showTime>11</showTime><font>2</font><color>20fff3</color><opacity>8</opacity>
  #|<position>0</position><background>0</background><contentType>0</contentType>
  #|<specialEffectType>2</specialEffectType>
  #|<likeCount>0</likeCount><plusCount>0</plusCount><dissCount>0</dissCount>
  #|<userInfo><senderAvatar></senderAvatar><uid>43</uid><udid>null</udid><name>u43</name></userInfo>
  #|<subType>0</subType><src>0</src><spoiler>false</spoiler><halfScreenShow>1</halfScreenShow>
  #|<scoreLevel>2</scoreLevel><emotionType>0</emotionType><imageEmotionType>0</imageEmotionType></bulletInfo>
  #|<bulletInfo><contentId>1626608551914007807</contentId><content>越界定位</content><parentId>0</parentId>
  #|<showTime>12</showTime><font>0</font><color>zzzzzz</color><opacity>0</opacity>
  #|<position>0</position><background>0</background><contentType>305</contentType>
  #|<likeCount>0</likeCount><plusCount>0</plusCount><dissCount>0</dissCount>
  #|<userInfo><senderAvatar></senderAvatar><uid></uid><udid>null</udid><name></name></userInfo>
  #|<subType>0</subType><src>0</src><spoiler>false</spoiler><halfScreenShow>1</halfScreenShow>
  #|<scoreLevel>9</scoreLevel><emotionType>0</emotionType><imageEmotionType>0</imageEmotionType></bulletInfo>
  #|</list></entry></data><sum>3</sum><validSum>3</validSum><duration>100</duration>
  #|<ts>2026-10-24 19:23:01</ts><makeVersion>106</makeVersion></danmu>

///|
/// 导入辅助：固定 ID Provider + 校验全绿
fn import_ok(xml : String, tvid : String) -> @v3.DanmakuBundle raise {
  let adapter = @xml.IqiyiXmlAdapter::with_media_id(tvid)
  let idp = @identity.DeterministicRecordIdProvider::new(1700000000000L)
  let batch = @adapter_api.DanmakuAdapter::import_bytes(
    adapter,
    @utf8.encode(xml),
    idp,
  )
  for r in batch.records {
    let issues = @validation.validate_record(r)
    assert_true(issues.is_empty())
  }
  batch
}

///|
test "基础字段映射：contentId/showTime/color/author/send_time" {
  let batch = import_ok(SAMPLE_XML, "1078946400")
  assert_eq(batch.records.length(), 2)
  assert_eq(batch.origins.length(), 2)
  let d0 = batch.records[0].data.unwrap()
  assert_eq(d0.time.unwrap().position_ms, 1000U)
  // 颜色 strict hex → ARGB888
  assert_eq(d0.appearance.unwrap().font.unwrap().color_argb, Some(16777215U))
  // font 不是字号 → 不发 size_px
  assert_eq(d0.appearance.unwrap().font.unwrap().size_px, None)
  // opacity(0-10) 无官方语义 → 不发
  assert_eq(d0.appearance.unwrap().font.unwrap().opacity, None)
  // contentType 0 → 滚动
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_SCROLL_RTL)
  // 作者
  assert_eq(d0.author.unwrap().id.unwrap().id, "1118164943387893")
  assert_eq(d0.author.unwrap().id.unwrap().domain, "iqiyi")
  // send_time 由 contentId 前 13 位推导
  let ts = d0.send_time.unwrap()
  assert_eq(ts.seconds, 1626608551L)
  assert_eq(ts.nanos, 914000000)
  // source_danmaku = contentId
  assert_eq(batch.origins[0].source_danmaku.unwrap().id, "1626608551914007805")
  assert_eq(@json_ext.origin_format(batch.origin_metas, batch.origins[0]), "iqiyi.xml")
  assert_eq(@json_ext.origin_platform(batch.origin_metas, batch.origins[0]), "iqiyi")
}

///|
test "数字实体（emoji）完整解码，不剥离" {
  let batch = import_ok(SAMPLE_XML, "1078946400")
  let d1 = batch.records[1].data.unwrap()
  match d1.content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "好看嘛姐妹们🌈")
    _ => fail("应为纯文本")
  }
}

///|
test "扩展载荷：原始字段与 userInfo 全量保留" {
  let batch = import_ok(SAMPLE_XML, "1078946400")
  let o0 = batch.origins[0]
  let raw = find_ext(o0.extensions, "iqiyi.raw").unwrap()
  let text = @utf8.decode(raw.data)
  assert_true(text.contains("font"))
  assert_true(text.contains("opacity"))
  assert_true(text.contains("spoiler"))
  let user = find_ext(o0.extensions, "iqiyi.user").unwrap()
  let utext = @utf8.decode(user.data)
  assert_true(utext.contains("senderAvatar"))
  assert_true(utext.contains("name"))
  // 文档级元数据
  let doc = @json_ext.find_origin_ext(batch.origin_metas, o0, "iqiyi.doc").unwrap()
  assert_true(@utf8.decode(doc.data).contains("make_version"))
}

///|
test "weight：v2 阈值表（同档按百分位分 8/9/10）" {
  let batch = import_ok(EDGE_XML, "t")
  // 样本 1 与 2 为 scoreLevel 1/2 各一条 → 单条时 > 分位不可达 → 最低档
  assert_eq(batch.weight_signals.length(), 0)
}

///|
test "position 与 contentType 不一致 → FieldLoss（以 contentType 为准）" {
  let batch = import_ok(EDGE_XML, "t")
  let d0 = batch.records[0].data.unwrap()
  // contentType=100 → TOP，尽管 position=0
  assert_eq(d0.appearance.unwrap().placement, @v3.PLACEMENT_TOP)
  let losses = batch.preservation.unwrap().field_losses
  assert_true(losses.iter().any(l => l.field_path.contains("position")))
}

///|
test "specialEffectType ∈1/2/3 → Native + TAG_ADVANCED" {
  let batch = import_ok(EDGE_XML, "t")
  let d1 = batch.records[1].data.unwrap()
  assert_true(d1.classification.unwrap().tags.contains(@v3.Tag::TAG_ADVANCED))
  match d1.content.unwrap().body {
    @v3.DanmakuContent_Body::Native(b) => assert_eq(@utf8.decode(b), "[特效]")
    _ => fail("特效弹幕应为 Native")
  }
}

///|
test "parentId≠0 → TAG_INTERACTIVE" {
  let batch = import_ok(EDGE_XML, "t")
  let d1 = batch.records[1].data.unwrap()
  assert_true(
    d1.classification.unwrap().tags.contains(@v3.Tag::TAG_INTERACTIVE),
  )
}

///|
test "越界 contentType(305) → UNSPECIFIED + FieldLoss" {
  let batch = import_ok(EDGE_XML, "t")
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.appearance.unwrap().placement, @v3.PLACEMENT_UNSPECIFIED)
  let losses = batch.preservation.unwrap().field_losses
  assert_true(losses.iter().any(l => l.field_path.contains("contentType")))
}

///|
test "坏颜色回退 0xFFFFFF + FieldLoss；空 uid → anonymous" {
  let batch = import_ok(EDGE_XML, "t")
  let d2 = batch.records[2].data.unwrap()
  assert_eq(d2.appearance.unwrap().font.unwrap().color_argb, Some(16777215U))
  assert_eq(d2.author.unwrap().id.unwrap().id, "anonymous")
  let losses = batch.preservation.unwrap().field_losses
  assert_true(losses.iter().any(l => l.field_path.contains("color")))
}

///|
test "分档外的 scoreLevel 不发 WeightSignal" {
  let batch = import_ok(EDGE_XML, "t")
  // 第 3 条 scoreLevel=9 → 无信号
  assert_eq(batch.weight_signals.length(), 0)
}

///|
test "原始字节整块内嵌 + 记录级 ByteRange 定位可切回原文" {
  let batch = import_ok(SAMPLE_XML, "1078946400")
  assert_eq(batch.attachments.length(), 1)
  let blob = batch.attachments[0].data
  assert_eq(@utf8.decode(blob), SAMPLE_XML)
  let att = batch.origin_links[0].origins[0]
  match att.locator.unwrap().locator {
    @v3.RecordLocator_Locator::ByteRange(br) => {
      let start = br.offset.to_int()
      let slice = Bytes::from_array(
        Array::makei(br.length.to_int(), i => blob[start + i]),
      )
      let text = @utf8.decode(slice)
      assert_true(text.has_prefix("<bulletInfo>"))
      assert_true(text.contains("1626608551914007805"))
    }
    _ => fail("应为 ByteRange")
  }
}

///|
test "detect：接受已解压明文；拒绝二进制/无根元素" {
  let adapter = @xml.IqiyiXmlAdapter::new()
  assert_true(
    @adapter_api.DanmakuAdapter::detect(adapter, @utf8.encode(SAMPLE_XML)),
  )
  assert_false(
    @adapter_api.DanmakuAdapter::detect(adapter, @utf8.encode("{\"a\":1}")),
  )
  assert_false(
    @adapter_api.DanmakuAdapter::detect(
      adapter,
      Bytes::from_array([0x0a, 0x06, 0x41, 0x30]),
    ),
  )
}

///|
test "结构化错误：code 非 A00000 / 非 XML" {
  let adapter = @xml.IqiyiXmlAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1L)
  let bad = "<danmu><code>E0001</code><data></data></danmu>"
  let r : Result[@v3.DanmakuBundle, Error] = Ok(
    @adapter_api.DanmakuAdapter::import_bytes(adapter, @utf8.encode(bad), idp),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("应拒绝非 A00000")
    Err(_) => ()
  }
  let r2 : Result[@v3.DanmakuBundle, Error] = Ok(
    @adapter_api.DanmakuAdapter::import_bytes(
      adapter,
      @utf8.encode("<html></html>"),
      idp,
    ),
  ) catch {
    e => Err(e)
  }
  match r2 {
    Ok(_) => fail("应拒绝非 danmu XML")
    Err(_) => ()
  }
}

///|
test "空文本弹幕跳过 + FieldLoss" {
  let xml = "<danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>1600000000000000001</contentId><content></content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><userInfo><uid>7</uid></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
  let batch = import_ok(xml, "")
  assert_eq(batch.records.length(), 0)
  let losses = batch.preservation.unwrap().field_losses
  assert_true(losses.iter().any(l => l.reason.contains("空文本")))
}

///|
test "导出：字段序与官方 proto 声明一致，可被自身重新导入" {
  let batch = import_ok(SAMPLE_XML, "1078946400")
  let tf = @xml.IqiyiXmlTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(tf, batch)
  let text = @utf8.decode(out)
  assert_true(
    text.has_prefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu>"),
  )
  assert_true(text.contains("<code>A00000</code>"))
  assert_true(text.contains("<dan_any "))
  assert_true(text.contains("<makeVersion>106</makeVersion>"))
  // 元素顺序：contentId 在 content 前，showTime 在 font 前
  let ic = text.find("<contentId>").unwrap()
  let ict = text.find("<content>").unwrap()
  let ist = text.find("<showTime>").unwrap()
  let ifo = text.find("<font>").unwrap()
  assert_true(ic < ict)
  assert_true(ist < ifo)
  // 颜色统一大写
  assert_true(text.contains("<color>FFFFFF</color>"))
  assert_false(text.contains("<color>ffffff</color>"))
  // 重新导入自身产物：仍是合法 iqiyi XML
  let idp = @identity.DeterministicRecordIdProvider::new(5L)
  let re = @adapter_api.DanmakuAdapter::import_bytes(
    @xml.IqiyiXmlAdapter::new(),
    out,
    idp,
  )
  assert_eq(re.records.length(), 2)
}

///|
test "导出：font/opacity 从扩展原值还原（不发明字号语义）" {
  let batch = import_ok(EDGE_XML, "t")
  let tf = @xml.IqiyiXmlTransformer::new()
  let text = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(tf, batch),
  )
  // 第 1 条 font=20 opacity=1（原始值，不是被换算的字号）
  assert_true(text.contains("<font>20</font>"))
  assert_true(text.contains("<opacity>1</opacity>"))
  // contentType 原始值 100 优先于由 Placement 反推值
  assert_true(text.contains("<contentType>100</contentType>"))
}

///|
test "反向转换器：Embed 内嵌可无损还原（含 send_time 与 tags）" {
  let src = import_ok(EDGE_XML, "t")
  // 模拟"无 iqiyi 来源"的 batch：清空 origins/links
  let stripped : @v3.DanmakuBundle = { ..src, origins: [], origin_links: [], }
  let tf = @xml.IqiyiXmlTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(tf, stripped)
  let text = @utf8.decode(out)
  assert_true(text.contains("<danAny>"))
  let idp = @identity.DeterministicRecordIdProvider::new(9L)
  let re = @adapter_api.DanmakuAdapter::import_bytes(
    @xml.IqiyiXmlAdapter::new(),
    out,
    idp,
  )
  assert_eq(re.records.length(), 3)
  // 语义无损：send_time / placement / tags 一致
  let orig0 = src.records[0].data.unwrap()
  let back0 = re.records[0].data.unwrap()
  assert_eq(back0.send_time.unwrap().seconds, orig0.send_time.unwrap().seconds)
  assert_eq(
    back0.appearance.unwrap().placement,
    orig0.appearance.unwrap().placement,
  )
  assert_eq(
    back0.classification.unwrap().tags,
    orig0.classification.unwrap().tags,
  )
  assert_eq(
    @json_ext.origin_fidelity(re.origin_metas, re.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
}

///|
test "反向转换器：Lossy 标记的重导入被拒绝" {
  let src = import_ok(EDGE_XML, "t")
  let stripped : @v3.DanmakuBundle = { ..src, origins: [], origin_links: [], }
  let tf = @xml.IqiyiXmlTransformer::with_options(@adapter_api.ExportEmbedPolicy::Lossy)
  let out = @adapter_api.DanmakuTransformer::export_bytes(tf, stripped)
  let text = @utf8.decode(out)
  assert_true(text.contains("<danAny>lossy</danAny>"))
  let idp = @identity.DeterministicRecordIdProvider::new(9L)
  let r : Result[@v3.DanmakuBundle, Error] = Ok(
    @adapter_api.DanmakuAdapter::import_bytes(
      @xml.IqiyiXmlAdapter::new(),
      out,
      idp,
    ),
  ) catch {
    e => Err(e)
  }
  match r {
    Ok(_) => fail("有损产物重导入应被拒绝")
    Err(_) => ()
  }
}

///|
test "反向转换器：带 iqiyi 来源直接还原（无内嵌载体）" {
  let batch = import_ok(SAMPLE_XML, "1078946400")
  let tf = @xml.IqiyiXmlTransformer::new()
  let text = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(tf, batch),
  )
  assert_false(text.contains("<danAny>"))
}

///|
test "真实线上片段回归：特效/回复/emoji 三条真实记录" {
  // 取自线上真实段（tvid=1078946400 第 1 段）的三条：特效弹幕、回复弹幕、含 emoji 的普通弹幕
  let xml = REAL_SNIPPET
  let batch = import_ok(xml, "1078946400")
  assert_eq(batch.records.length(), 3)
  let adv = batch.records.filter(r => {
    let tags = r.data.unwrap().classification.unwrap().tags
    tags.contains(@v3.Tag::TAG_ADVANCED)
  })
  assert_eq(adv.length(), 1)
  let inter = batch.records.filter(r => {
    let tags = r.data.unwrap().classification.unwrap().tags
    tags.contains(@v3.Tag::TAG_INTERACTIVE)
  })
  assert_eq(inter.length(), 1)
  assert_true(batch.records.all(r => r.data.unwrap().send_time is Some(_)))
}

///|
/// 记录级保真不得串号：[7] 的损失不能算到 [70] 头上
test "记录级 semantic_fidelity 不跨记录串号（[7] vs [70]）" {
  // 造 71 条：第 7 条坏颜色（有损失），其余正常
  let ids : Array[String] = []
  for i in 0..<71 {
    let mut tail = i.to_string()
    while tail.length() < 9 {
      tail = "0" + tail
    }
    let id = "1626608551914" + tail
    let color = if i == 7 { "zzzzzz" } else { "ffffff" }
    let bi = "<bulletInfo><contentId>\{id}</contentId><content>c\{i}</content><showTime>1</showTime><color>\{color}</color><contentType>0</contentType><userInfo><uid>u\{i}</uid></userInfo></bulletInfo>"
    ids.push(bi)
  }
  let xml = "<danmu><code>A00000</code><data><entry><int>1</int><list>\{ids.join("")}</list></entry></data><sum>71</sum></danmu>"
  let batch = import_ok(xml, "t")
  assert_eq(batch.records.length(), 71)
  // 第 7 条 PARTIAL，第 70 条必须仍是 EXACT_SEMANTIC
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[7]).unwrap().semantic_fidelity,
    @v3.FIDELITY_PARTIAL,
  )
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[70]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
  assert_eq(
    @json_ext.origin_fidelity(batch.origin_metas, batch.origins[0]).unwrap().semantic_fidelity,
    @v3.FIDELITY_EXACT_SEMANTIC,
  )
}

///|
/// 导出补写的 addTime 让 XML→PB 方向也能拿到真实发送时间（跨格式互通）
test "导出补写 addTime：XML 源导出后可由 PB adapter 读出发送时间" {
  let batch = import_ok(SAMPLE_XML, "1078946400")
  let xml_text = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(
      @xml.IqiyiXmlTransformer::new(),
      batch,
    ),
  )
  // 元素存在且值为 send_time 毫秒
  assert_true(xml_text.contains("<addTime>1626608551914</addTime>"))
  assert_true(xml_text.contains("<addTime>1623406878219</addTime>"))
}

// ---------------------------------------------------------------------------
// 2026-11-29 审查缺陷回归测试（每条都对应一个真实数据损失）
// ---------------------------------------------------------------------------

///|
/// 缺陷 6：ASCII 数字实体（&#60; 等）曾被解成数组 Show 形式 "[60]"
/// 2026-11-29 起解析交给 Milky2018/xml，本测试改为**经解析器**断言端到端结果。
test "回归：ASCII 数字实体正确解码（不是 [60]）" {
  let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>1626608551914000001</contentId><content>a&#60;b&#34;x&#34;&#9;tab&#128514;</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><userInfo><uid>1</uid></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
  let batch = import_ok(xml, "t")
  match batch.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "a<b\"x\"\ttab😂")
    _ => fail("应为纯文本弹幕")
  }
}

///|
/// 缺陷 1：XML 导出曾从 iqiyi.raw 读 userInfo，导致 name/avatar 被清空
test "回归：XML 往返保留 userInfo 的 name/senderAvatar（不丢）" {
  let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>1626608551914007805</contentId><content>u</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><userInfo><senderAvatar>https://pic/x.png</senderAvatar><uid>777</uid><udid>dev-1</udid><name>真实昵称</name><vipLevel>3</vipLevel></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
  let batch = import_ok(xml, "t")
  let out = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(
      @xml.IqiyiXmlTransformer::new(),
      batch,
    ),
  )
  assert_true(out.contains("<senderAvatar>https://pic/x.png</senderAvatar>"))
  assert_true(out.contains("<name>真实昵称</name>"))
  // udid 不再是硬编码 "null"，原值保留
  assert_true(out.contains("<udid>dev-1</udid>"))
  // 契约外 userInfo 字段也回放
  assert_true(out.contains("<vipLevel>3</vipLevel>"))
}

///|
/// 缺陷 2：XML 导出曾完全不写 specialEffectType → 重导入后失去 TAG_ADVANCED
test "回归：XML 往返保留 specialEffectType 与 TAG_ADVANCED" {
  let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>1626608551914007805</contentId><content>特效</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><specialEffectType>3</specialEffectType><userInfo><uid>1</uid></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
  let batch = import_ok(xml, "t")
  assert_true(
    batch.records[0].data.unwrap().classification.unwrap().tags.contains(
      @v3.Tag::TAG_ADVANCED,
    ),
  )
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @xml.IqiyiXmlTransformer::new(),
    batch,
  )
  assert_true(
    @utf8.decode(out).contains("<specialEffectType>3</specialEffectType>"),
  )
  let idp = @identity.DeterministicRecordIdProvider::new(3L)
  let re = @adapter_api.DanmakuAdapter::import_bytes(
    @xml.IqiyiXmlAdapter::new(),
    out,
    idp,
  )
  assert_true(
    re.records[0].data.unwrap().classification.unwrap().tags.contains(
      @v3.Tag::TAG_ADVANCED,
    ),
  )
}

///|
/// 缺陷 5：minVersion 曾被收集却从不持久化
test "回归：XML 往返保留 minVersion" {
  let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>1626608551914007805</contentId><content>m</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><minVersion><iPhone>9.6.0</iPhone><iPad>9.6.1</iPad><GPhone>9.6.2</GPhone><GPad>9.6.3</GPad></minVersion><userInfo><uid>1</uid></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
  let batch = import_ok(xml, "t")
  let mv = find_ext(batch.origins[0].extensions, "iqiyi.min_version").unwrap()
  assert_true(@utf8.decode(mv.data).contains("9.6.2"))
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @xml.IqiyiXmlTransformer::new(),
    batch,
  )
  let text = @utf8.decode(out)
  assert_true(text.contains("<minVersion><iPhone>9.6.0</iPhone>"))
  assert_true(text.contains("<GPad>9.6.3</GPad>"))
}

///|
/// 缺陷 2b：未知的 bulletInfo 叶子字段必须整体回放（未来新字段不丢）
test "回归：未知 bulletInfo 叶子字段导出回放" {
  let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>1626608551914007805</contentId><content>x</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><futureField>new-value</futureField><userInfo><uid>1</uid></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
  let batch = import_ok(xml, "t")
  let out = @utf8.decode(
    @adapter_api.DanmakuTransformer::export_bytes(
      @xml.IqiyiXmlTransformer::new(),
      batch,
    ),
  )
  assert_true(out.contains("<futureField>new-value</futureField>"))
}

///|
/// 端到端：真实线上片段 → 导入 → 导出 → Python 等外部解析器可解析的结构校验
/// （这里用本包解析器 + 关键元素存在性双重确认）
test "端到端：真实片段往返后结构完好（含 userInfo/specialEffectType）" {
  let batch = import_ok(REAL_SNIPPET, "1078946400")
  let out = @adapter_api.DanmakuTransformer::export_bytes(
    @xml.IqiyiXmlTransformer::new(),
    batch,
  )
  let text = @utf8.decode(out)
  // 文档骨架
  assert_true(
    text.has_prefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu>"),
  )
  assert_true(text.has_suffix("</danmu>"))
  assert_true(text.contains("<code>A00000</code>"))
  // 每条都有 userInfo 与 contentId
  let bi_count = count_substring(text, "<bulletInfo>")
  let ui_count = count_substring(text, "<userInfo>")
  let cid_count = count_substring(text, "<contentId>")
  assert_eq(bi_count, 3)
  assert_eq(ui_count, bi_count)
  assert_eq(cid_count, bi_count)
  // 特效弹幕的 specialEffectType 回来
  assert_true(text.contains("<specialEffectType>"))
  // 重导入仍然 3 条且保真
  let idp = @identity.DeterministicRecordIdProvider::new(11L)
  let re = @adapter_api.DanmakuAdapter::import_bytes(
    @xml.IqiyiXmlAdapter::new(),
    out,
    idp,
  )
  assert_eq(re.records.length(), 3)
  let adv = re.records.filter(r => {
    let tags = r.data.unwrap().classification.unwrap().tags
    tags.contains(@v3.Tag::TAG_ADVANCED)
  })
  assert_eq(adv.length(), 1)
}

///|
fn count_substring(hay : String, needle : String) -> Int32 {
  let mut n = 0
  let hn = hay.length()
  let nn = needle.length()
  let mut i = 0
  while i + nn <= hn {
    let mut k = 0
    let mut ok = true
    while k < nn {
      match (hay.get_char(i + k), needle.get_char(k)) {
        (Some(a), Some(b)) =>
          if a != b {
            ok = false
            break
          }
        _ => {
          ok = false
          break
        }
      }
      k += 1
    }
    if ok {
      n += 1
      i += nn
    } else {
      i += 1
    }
  }
  n
}

// ---------------------------------------------------------------------------
// 2026-11-29：解析交给 Milky2018/xml（严格 Reader）后的回归测试
// ---------------------------------------------------------------------------

///|
/// 拼一条最小可导入的 iqiyi XML
fn one_bullet(content_id : String, content : String) -> String {
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>\{content_id}</contentId><content>\{content}</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><userInfo><uid>1</uid></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
}

///|
/// 命名实体按语义落成真实字符（不是字面 "&nbsp;"）
test "实体语义：&nbsp; 解成 NBSP、&hellip; 解成 …" {
  let xml = one_bullet("1626608551914000002", "a&nbsp;b&hellip;c&amp;d")
  let batch = import_ok(xml, "t")
  match batch.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => {
      assert_eq(t, "a\u{00A0}b\u{2026}c&d")
      assert_false(t.contains("&nbsp;"))
    }
    _ => fail("应为纯文本弹幕")
  }
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("词法归一化"))
}

///|
/// 裸 & 与非法控制字符：转义/剔除后仍可导入，note 上报
test "容错：裸 & 转义、非法控制字符剔除" {
  let xml = one_bullet("1626608551914000003", "x & y\u{01}z")
  let batch = import_ok(xml, "t")
  match batch.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "x & yz")
    _ => fail("应为纯文本弹幕")
  }
  let note = batch.preservation.unwrap().note.unwrap()
  assert_true(note.contains("转义非法片段"))
  assert_true(note.contains("剔除"))
}

///|
/// 非 BMP 字符在记录之前：ByteRange 仍精确切回原始字节
test "ByteRange：emoji 在记录之前也定位正确" {
  let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>1626608551914000004</contentId><content>😀正文</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><userInfo><uid>1</uid></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
  let bytes = @utf8.encode(xml)
  let batch = import_ok(xml, "t")
  let br = match batch.origin_links[0].origins[0].locator.unwrap().locator {
    @v3.RecordLocator_Locator::ByteRange(br) => br
    _ => fail("应为 ByteRange")
  }
  let slice = Bytes::from_array(
    Array::makei(br.length.to_int(), i => bytes[br.offset.to_int() + i]),
  )
  let text = @utf8.decode(slice)
  assert_true(text.has_prefix("<bulletInfo>"))
  assert_true(text.has_suffix("</bulletInfo>"))
  assert_true(text.contains("<content>😀正文</content>"))
}

///|
/// bulletInfo 内自闭合叶子元素：按空串收进 fields
test "结构：bulletInfo 内自闭合叶子元素收为空串" {
  let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>1626608551914000005</contentId><content>t</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><specialEffectType/><userInfo><uid>1</uid></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
  let batch = import_ok(xml, "t")
  // 自闭合 specialEffectType 视为空串 → 不产生 TAG_ADVANCED（值为空）
  assert_eq(batch.records.length(), 1)
}

///|
/// 未闭合根元素：MalformedInput 带行:列
test "错误：未闭合根元素 → MalformedInput 带行:列" {
  let xml = "<danmu><code>A00000</code><data>"
  let adapter = @xml.IqiyiXmlAdapter::new()
  let idp = @identity.DeterministicRecordIdProvider::new(1L)
  let reason = Ref("")
  let r : Result[Unit, Error] = try {
    ignore(
      @adapter_api.DanmakuAdapter::import_bytes(adapter, @utf8.encode(xml), idp),
    )
    Ok(())
  } catch {
    e => {
      match e {
        @adapter_api.AdapterError::MalformedInput(m) => reason.val = m
        _ => ()
      }
      Ok(())
    }
  }
  let _ = r
  assert_true(reason.val.contains(":"))
}

///|
/// 导出：NBSP / emoji 字面输出，& 转义，往返语义一致
test "导出：& / NBSP / emoji 往返闭环" {
  let xml = one_bullet("1626608551914000006", "A&amp;B\u{00A0}C😀")
  let batch = import_ok(xml, "t")
  let tf = @xml.IqiyiXmlTransformer::new()
  let out = @adapter_api.DanmakuTransformer::export_bytes(tf, batch)
  let text = @utf8.decode(out)
  assert_true(text.contains("A&amp;B\u{00A0}C😀"))
  assert_false(text.contains("&nbsp;"))
  let re = import_ok(text, "t")
  match re.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => assert_eq(t, "A&B\u{00A0}C😀")
    _ => fail("应为纯文本弹幕")
  }
}

// ---------------------------------------------------------------------------
// 正文未转义的 `<`（导出方用模板拼 XML、没走 XML 库）
// ---------------------------------------------------------------------------

///|
/// 拼一条带 userInfo/name 的最小可导入 iqiyi XML（content 与 name 原样嵌入，不做转义）
fn one_bullet_raw(content_id : String, content : String, name : String) -> String {
  "<?xml version=\"1.0\" encoding=\"UTF-8\"?><danmu><code>A00000</code><data><entry><int>1</int><list><bulletInfo><contentId>\{content_id}</contentId><content>\{content}</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><userInfo><uid>1</uid><name>\{name}</name></userInfo></bulletInfo></list></entry></data><sum>1</sum></danmu>"
}

///|
/// 取第 i 条记录的正文
fn iq_text(batch : @v3.DanmakuBundle, i : Int) -> String raise {
  match batch.records[i].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::Text(t) => t
    _ => fail("应为纯文本弹幕")
  }
}

///|
/// 导出方用模板拼 XML、没走 XML 库时正文里的 `<` 不会转义。
/// `<content>` 与 userInfo 的 `<name>` 是用户自由文本的叶子元素：其中未转义的 `<`
/// 不论后面接什么（能起名的 CJK / 泰文数字 / `<b>` 标签状片段 / em dash / 空格）都是字面文本——
/// 既不能当成子元素把标签状片段吞掉，也不能让严格解析器整份拒绝。
test "容错：content 与 name 里未转义的 < 按字面量保留，ByteRange 切回原始字节" {
  let cases = [
    ("1626608551914000010", "前<b>中</b>后"),
    ("1626608551914000011", "o(๑><๑）"),
    ("1626608551914000012", "<——钢丝玩家"),
    ("1626608551914000013", "Ciallo～(∠・ω< )⌒★"),
  ]
  for case in cases {
    let (id, raw) = case
    let name = "昵<称>称"
    let xml = one_bullet_raw(id, raw, name)
    let bytes = @utf8.encode(xml)
    let batch = import_ok(xml, "t")
    assert_eq(batch.records.length(), 1)
    assert_eq(iq_text(batch, 0), raw)
    // 记录级 ByteRange 切出的是**原始**记录：裸 < 原样在
    let br = match batch.origin_links[0].origins[0].locator.unwrap().locator {
      @v3.RecordLocator_Locator::ByteRange(br) => br
      _ => fail("应为 ByteRange")
    }
    let slice = Bytes::from_array(
      Array::makei(br.length.to_int(), i => bytes[br.offset.to_int() + i]),
    )
    let expect = "<bulletInfo><contentId>\{id}</contentId><content>\{raw}</content><showTime>1</showTime><color>ffffff</color><contentType>0</contentType><userInfo><uid>1</uid><name>\{name}</name></userInfo></bulletInfo>"
    assert_eq(@utf8.decode(slice), expect)
    // 昵称同样保留字面量，导出时正确转义
    let tf = @xml.IqiyiXmlTransformer::new()
    let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(tf, batch))
    assert_true(out.contains("<name>昵&lt;称&gt;称</name>"))
    assert_false(out.contains("<称>"))
    assert_true(batch.preservation.unwrap().note.unwrap().contains("转义非法片段"))
  }
}

///|
/// 导出必须正确转义：content / name 里的 `<` `>` `&` `]]>` 走 XML 库转义输出，
/// 绝不像模板拼接那样把裸 `<` 写进正文；产物能被自身重导入还原
test "导出：content 与 name 里的 < > & 与 ]]> 正确转义，产物可被自身重导入" {
  let xml = one_bullet_raw(
    "1626608551914000020",
    "&lt;b&gt;中&lt;/b&gt;后 &amp; &quot;q&quot; &apos;a&apos; &gt; &lt;3]]&gt;",
    "名&amp;字&lt;x&gt;",
  )
  let batch = import_ok(xml, "t")
  let text = "<b>中</b>后 & \"q\" 'a' > <3]]>"
  assert_eq(iq_text(batch, 0), text)
  let tf = @xml.IqiyiXmlTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(tf, batch))
  // 必须转义的字符都转义了，正文里没有裸 <
  assert_true(out.contains("<content>&lt;b&gt;中&lt;/b&gt;后 &amp;"))
  assert_true(out.contains("&lt;3]]&gt;</content>"))
  assert_true(out.contains("<name>名&amp;字&lt;x&gt;</name>"))
  assert_false(out.contains("<b>"))
  assert_false(out.contains("<x>"))
  assert_false(out.contains("<3"))
  let again = import_ok(out, "t")
  assert_eq(again.records.length(), 1)
  assert_eq(iq_text(again, 0), text)
}

///|
fn assert_iqiyi_strict_xml_ok(xml : String) -> Unit raise {
  let reader = @x.Reader::from_string(xml)
  let mut done = false
  while !done {
    let ev = reader.read_event()
    match ev.kind {
      @x.EventKind::Eof => done = true
      _ => ()
    }
  }
}

///|
test "XML 1.0 非法字符：导入允许、导出过滤并严格合法" {
  // 1. 输入侧允许含 U+0008 的非标 XML
  let dirty_in = one_bullet_raw("1700000000000000001", "甲\u{08}乙", "昵\u{08}称")
  let parsed = import_ok(dirty_in, "t")
  assert_eq(parsed.records.length(), 1)
  assert_eq(iq_text(parsed, 0), "甲乙")

  // 2. 外来 Bundle 含 U+0008 / NUL / U+FFFE 等非法字符，导出 iqiyi-xml 不报错且严格合法
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 2000U, duration_ms: None }),
    author: Some({ id: Some({ domain: "qq", id: "uid\u{08}9" }) }),
    classification: None,
    appearance: Some({
      placement: @v3.PLACEMENT_SCROLL_RTL,
      font: Some({
        size_px: Some(25U),
        color_argb: Some(0xFFFFFFFFU),
        opacity: None,
        gradient: None,
        bold: None,
      }),
    }),
    content: Some({
      body: @v3.DanmakuContent_Body::Text("甲\u{08}乙\u{00}\u{0B}\t\n\r😀\u{FFFE}"),
    }),
    send_time: Some({ seconds: 1700000000L, nanos: 0 }),
  }
  let batch : @v3.DanmakuBundle = {
    ..@v3.DanmakuBundle::default(),
    records: [
      {
        id: "r-iq-bs",
        data: Some(data),
        content_digest: Some(@digest.semantic_digest(data)),
      },
    ],
  }
  let tf = @xml.IqiyiXmlTransformer::new()
  let out = @utf8.decode(@adapter_api.DanmakuTransformer::export_bytes(tf, batch))
  assert_iqiyi_strict_xml_ok(out)
  assert_false(out.contains("\u{08}"))
  assert_false(out.contains("\u{00}"))
  assert_false(out.contains("\u{FFFE}"))
  assert_true(out.contains("<content>甲乙\t\n&#13;😀</content>"))
  assert_true(out.contains("<uid>uid9</uid>"))
}

