// script-convert 测试：字表完整性、简繁双向转换、自定义词条、富文本、Native 保留与摘要重算。

///|
fn[T : @lib.Write] sc_to_bytes(msg : T) -> Bytes {
  let buf : @buffer.Buffer = Buffer()
  ignore(
    try {
      msg.write(buf)
      Ok(())
    } catch {
      e => Err(e)
    },
  )
  buf.to_bytes()
}

///|
fn sc_empty_batch() -> @v3.DanmakuBundle {
  {
    records: [],
    origins: [],
    origin_links: [],
    attachments: [],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None,
    header: None,
    origin_metas: [],
  }
}

///|
fn sc_batch(records : Array[@v3.DanmakuRecord]) -> @v3.DanmakuBundle {
  { ..sc_empty_batch(), records, }
}

///|
fn sc_record(id : String, body : @v3.DanmakuContent_Body) -> @v3.DanmakuRecord {
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None, }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body, }),
    send_time: None,
  }
  { id, data: Some(data), content_digest: None, }
}

///|
fn sc_rich_record(
  id : String,
  blocks : Array[@v3.RichTextBlock],
) -> @v3.DanmakuRecord {
  let rich : @v3.RichText = @v3.RichText::{ blocks, }
  sc_record(id, @v3.DanmakuContent_Body::RichText(rich))
}

///|
fn sc_text_block(text : String) -> @v3.RichTextBlock {
  { block: @v3.RichTextBlock_Block::Text(text), }
}

///|
fn sc_notset_block() -> @v3.RichTextBlock {
  { block: @v3.RichTextBlock_Block::NotSet, }
}

///|
fn sc_text_of(r : @v3.DanmakuRecord) -> String {
  match r.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(text) => text
            _ => ""
          }
        None => ""
      }
    None => ""
  }
}

///|
fn sc_simp_config() -> @v3.ScriptConvertConfig {
  {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_SIMPLIFIED,
    custom_entries: [],
  }
}

///|
fn sc_trad_config() -> @v3.ScriptConvertConfig {
  {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_TRADITIONAL,
    custom_entries: [],
  }
}

///|
test "table：TRAD/SIMP 等长、主表与变体表键唯一且覆盖高频字" {
  assert_eq(TRAD.length(), SIMP.length())
  assert_eq(TRAD.char_length(), SIMP.char_length())
  assert_true(TRAD.length() >= 1500 && TRAD.length() <= 2500)
  let seen_trad : Map[Char, Bool] = Map([])
  for c in TRAD {
    assert_true(!seen_trad.contains(c))
    seen_trad[c] = true
  }
  let seen_simp : Map[Char, Bool] = Map([])
  for c in SIMP {
    assert_true(!seen_simp.contains(c))
    seen_simp[c] = true
  }
  assert_eq(TRAD_VARIANTS.length(), SIMP_VARIANTS.length())
  let seen_variant : Map[Char, Bool] = Map([])
  for c in TRAD_VARIANTS {
    assert_true(!seen_variant.contains(c))
    assert_true(!seen_trad.contains(c))
    seen_variant[c] = true
  }
  assert_true(TRAD.contains("動"))
  assert_true(TRAD.contains("體"))
  assert_true(TRAD.contains("係"))
  assert_true(TRAD_VARIANTS.contains("裡"))
  assert_true(TRAD_VARIANTS.contains("髮"))
}

///|
test "convert_text TO_SIMPLIFIED：常见弹幕用字与变体映射" {
  let cfg = sc_simp_config()
  assert_eq(
    convert_text(
      "動畫彈幕視頻國學時說會歡樂體經過還這個們", cfg,
    ),
    "动画弹幕视频国学时说会欢乐体经过还这个们",
  )
  assert_eq(
    convert_text("進擊龍鳳劍魔聲優畫質劇場版總集話", cfg),
    "进击龙凤剑魔声优画质剧场版总集话",
  )
  assert_eq(
    convert_text("譯錯絕對關係樣實際網絡紅藍綠黃顏色", cfg),
    "译错绝对关系样实际网络红蓝绿黄颜色",
  )
  assert_eq(convert_text("裡髮乾臺鐘麵", cfg), "里发干台钟面")
  assert_eq(
    convert_text("你好，世界！123 ABC", cfg),
    "你好，世界！123 ABC",
  )
}

///|
test "convert_text TO_TRADITIONAL：简体转繁体与反向配对" {
  let cfg = sc_trad_config()
  assert_eq(
    convert_text(
      "动画弹幕视频国学时说会欢乐体经过还这个们", cfg,
    ),
    "動畫彈幕視頻國學時說會歡樂體經過還這個們",
  )
  assert_eq(
    convert_text("进击龙凤剑魔声优画质剧场版总集话", cfg),
    "進擊龍鳳劍魔聲優畫質劇場版總集話",
  )
  assert_eq(
    convert_text("译错绝对关系样实际网络红蓝绿黄颜色", cfg),
    "譯錯絕對關係樣實際網路紅藍綠黃顏色",
  )
  assert_eq(convert_text("关系", cfg), "關係")
  assert_eq(
    convert_text("你好，世界！123 ABC", cfg),
    "你好，世界！123 ABC",
  )
  let custom : @v3.ScriptConvertConfig = {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_TRADITIONAL,
    custom_entries: [
      { from: "内存", to: "記憶體", },
      { from: "鼠标", to: "滑鼠", },
    ],
  }
  assert_eq(convert_text("内存鼠标", custom), "記憶體滑鼠")
}

///|
test "convert_text custom_entries：多字词条先于逐字映射替换" {
  let cfg : @v3.ScriptConvertConfig = {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_SIMPLIFIED,
    custom_entries: [
      { from: "視頻", to: "视频", },
      { from: "軟件", to: "软件", },
      { from: "滑鼠", to: "鼠标", },
      { from: "記憶體", to: "内存", },
      { from: "", to: "应忽略", },
      { from: "ABC", to: "ABC", },
    ],
  }
  assert_eq(
    convert_text("觀看視頻，軟件與滑鼠記憶體", cfg),
    "观看视频，软件与鼠标内存",
  )
  assert_eq(convert_text("視頻視頻", cfg), "视频视频")
  assert_eq(convert_text("ABC", cfg), "ABC")
  let plain = sc_simp_config()
  assert_eq(convert_text("記憶體", plain), "内存")
  assert_eq(convert_text("滑鼠", plain), "鼠标")
}

///|
test "convert_text UNSPECIFIED：无操作且不应用 custom_entries" {
  let cfg : @v3.ScriptConvertConfig = {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_UNSPECIFIED,
    custom_entries: [{ from: "動畫", to: "替换", }],
  }
  assert_eq(convert_text("動畫彈幕", cfg), "動畫彈幕")
  assert_eq(convert_text("ABC", cfg), "ABC")
}

///|
test "RichText：仅文本块转换、NotSet 保留，输入不被修改" {
  let cfg = sc_simp_config()
  let original = sc_rich_record("rich", [
    sc_text_block("動畫"),
    sc_notset_block(),
    sc_text_block("彈幕"),
  ])
  let batch = sc_batch([original])
  let before = sc_to_bytes(batch)
  let out = apply_script_convert(batch, cfg)
  assert_eq(sc_to_bytes(batch), before)
  assert_eq(out.report.input_count, 1U)
  assert_eq(out.report.converted_count, 1U)
  match out.batch.records[0].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::RichText(rt) => {
      assert_eq(rt.blocks.length(), 3)
      assert_eq(rt.blocks[0].block, @v3.RichTextBlock_Block::Text("动画"))
      assert_eq(rt.blocks[1].block, @v3.RichTextBlock_Block::NotSet)
      assert_eq(rt.blocks[2].block, @v3.RichTextBlock_Block::Text("弹幕"))
    }
    _ => fail("expected RichText body")
  }
  match original.data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::RichText(rt) => {
      assert_eq(rt.blocks[0].block, @v3.RichTextBlock_Block::Text("動畫"))
      assert_eq(rt.blocks[2].block, @v3.RichTextBlock_Block::Text("彈幕"))
    }
    _ => fail("expected original RichText body")
  }
}

///|
test "RichText 无变化时不重算摘要" {
  let r = sc_rich_record("same", [sc_text_block("abc"), sc_notset_block()])
  let data = r.data.unwrap()
  let original_digest = @digest.semantic_digest(data)
  let r = { ..r, content_digest: Some(original_digest), }
  let out = apply_script_convert(sc_batch([r]), sc_simp_config())
  assert_eq(out.report.converted_count, 0U)
  assert_eq(out.batch.records[0].content_digest, Some(original_digest))
}

///|
test "Native 与 NotSet：内容原样保留且不重算摘要" {
  let raw : Bytes = @utf8.encode("動畫不能改")
  let native_rec = sc_record("native", @v3.DanmakuContent_Body::Native(raw))
  let native_data = native_rec.data.unwrap()
  let native_digest = @digest.semantic_digest(native_data)
  let native_rec = { ..native_rec, content_digest: Some(native_digest), }
  let notset_rec = sc_record("notset", @v3.DanmakuContent_Body::NotSet)
  let batch = sc_batch([native_rec, notset_rec])
  let before = sc_to_bytes(batch)
  let out = apply_script_convert(batch, sc_simp_config())
  assert_eq(sc_to_bytes(batch), before)
  assert_eq(out.report.input_count, 2U)
  assert_eq(out.report.converted_count, 0U)
  assert_eq(sc_to_bytes(out.batch), before)
  assert_eq(
    out.batch.records[0].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Native(raw),
  )
  assert_eq(out.batch.records[0].content_digest, Some(native_digest))
  assert_eq(
    out.batch.records[1].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::NotSet,
  )
}

///|
test "apply_script_convert：混合记录仅统计并重算文本变化者" {
  let changed = sc_record("changed", @v3.DanmakuContent_Body::Text("動畫"))
  let same = sc_record("same", @v3.DanmakuContent_Body::Text("abc"))
  let same_data = same.data.unwrap()
  let same_digest = @digest.semantic_digest(same_data)
  let same = { ..same, content_digest: Some(same_digest), }
  let native_rec = sc_record(
    "native",
    @v3.DanmakuContent_Body::Native(@utf8.encode("彈幕")),
  )
  let rich_same = sc_rich_record("rich_same", [sc_text_block("abc")])
  let rich_changed = sc_rich_record("rich_changed", [sc_text_block("視頻")])
  let batch = sc_batch([changed, same, native_rec, rich_same, rich_changed])
  let before = sc_to_bytes(batch)
  let custom : @v3.ScriptConvertConfig = {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_SIMPLIFIED,
    custom_entries: [{ from: "視頻", to: "视频", }],
  }
  let out = apply_script_convert(batch, custom)
  assert_eq(sc_to_bytes(batch), before)
  assert_eq(out.report.input_count, 5U)
  assert_eq(out.report.converted_count, 2U)
  assert_eq(sc_text_of(out.batch.records[0]), "动画")
  assert_eq(out.batch.records[1].content_digest, Some(same_digest))
  assert_eq(out.batch.records[1].data.unwrap(), same_data)
  assert_eq(
    out.batch.records[2].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Native(@utf8.encode("彈幕")),
  )
  assert_true(out.batch.records[3].content_digest is None)
  match out.batch.records[4].data.unwrap().content.unwrap().body {
    @v3.DanmakuContent_Body::RichText(rt) =>
      assert_eq(rt.blocks[0].block, @v3.RichTextBlock_Block::Text("视频"))
    _ => fail("expected RichText body")
  }
}

///|
test "digest：文本变化后按新语义体重算 content_digest" {
  let original = sc_record("r", @v3.DanmakuContent_Body::Text("動畫"))
  let batch = sc_batch([original])
  let before = sc_to_bytes(batch)
  let out = apply_script_convert(batch, sc_simp_config())
  assert_eq(sc_to_bytes(batch), before)
  let record = out.batch.records[0]
  assert_eq(sc_text_of(record), "动画")
  let expected = @digest.semantic_digest(record.data.unwrap())
  let digest = record.content_digest.unwrap()
  assert_eq(digest.algorithm, "sha256")
  assert_eq(digest.value, expected.value)
  assert_true(
    record.content_digest.unwrap().value !=
    @digest.semantic_digest(batch.records[0].data.unwrap()).value,
  )
  assert_true(batch.records[0].content_digest is None)
}

///|
test "apply_script_convert UNSPECIFIED：原样返回且 converted_count 为 0" {
  let cfg : @v3.ScriptConvertConfig = {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_UNSPECIFIED,
    custom_entries: [{ from: "動畫", to: "替换", }],
  }
  let batch = sc_batch([sc_record("r", @v3.DanmakuContent_Body::Text("動畫"))])
  let before = sc_to_bytes(batch)
  let out = apply_script_convert(batch, cfg)
  assert_eq(out.report.input_count, 1U)
  assert_eq(out.report.converted_count, 0U)
  assert_eq(out.report.algorithm_id, PLUGIN_ID)
  assert_eq(out.report.algorithm_version, "1")
  assert_eq(sc_to_bytes(out.batch), before)
}

///|
test "plugin_manifest：声明 apply 的精确类型与能力" {
  let manifest = plugin_manifest()
  assert_eq(manifest.plugin_id, "dan_any.plugin.script-convert")
  assert_eq(manifest.plugin_id, PLUGIN_ID)
  assert_eq(manifest.version, "0.1.0")
  assert_eq(manifest.methods.length(), 1)
  let spec = manifest.methods[0]
  assert_eq(spec.name, "apply")
  assert_eq(spec.input_type, "dan_any.v3.DanmakuBundle")
  assert_eq(spec.config_type, "dan_any.v3.ScriptConvertConfig")
  assert_eq(spec.report_type, "dan_any.v3.ScriptConvertReport")
  assert_eq(spec.returns_bundle, true)
  assert_eq(spec.resumable, false)
}

///|
test "run_plugin：错误 plugin_id / method 与非法输入返回对应状态" {
  let bad_plugin = run_plugin({
    ..Default::default(),
    plugin_id: "wrong-plugin",
    method_: "apply",
    payload: sc_batch([]) |> sc_to_bytes,
  })
  assert_eq(bad_plugin.status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN)
  let bad_method = run_plugin({
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "nope",
    payload: sc_batch([]) |> sc_to_bytes,
  })
  assert_eq(bad_method.status, @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD)
  let bad_payload = run_plugin({
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "apply",
    payload: Bytes::from_array([0x0F]),
  })
  assert_eq(bad_payload.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)
  let bad_config = run_plugin({
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "apply",
    payload: sc_batch([]) |> sc_to_bytes,
    config: Bytes::from_array([0x0F]),
  })
  assert_eq(bad_config.status, @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT)
}

///|
test "run_plugin：apply 往返输出转换批次与报告" {
  let batch = sc_batch([
    sc_record("text", @v3.DanmakuContent_Body::Text("動畫視頻")),
    sc_record("native", @v3.DanmakuContent_Body::Native(@utf8.encode("原生"))),
  ])
  let config : @v3.ScriptConvertConfig = {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_SIMPLIFIED,
    custom_entries: [{ from: "視頻", to: "视频", }],
  }
  let req : @v3.PluginRequest = {
    ..Default::default(),
    plugin_id: PLUGIN_ID,
    method_: "apply",
    payload: batch |> sc_to_bytes,
    config: config |> sc_to_bytes,
  }
  let resp = run_plugin(req)
  assert_eq(resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let out = @v3.DanmakuBundle::read(
    @lib.BytesReader::from_bytes(resp.output_bundle),
  )
  assert_eq(out.records.length(), 2)
  assert_eq(sc_text_of(out.records[0]), "动画视频")
  assert_eq(
    out.records[1].data.unwrap().content.unwrap().body,
    @v3.DanmakuContent_Body::Native(@utf8.encode("原生")),
  )
  let report = @v3.ScriptConvertReport::read(
    @lib.BytesReader::from_bytes(resp.report),
  )
  assert_eq(report.input_count, 2U)
  assert_eq(report.converted_count, 1U)
  assert_eq(report.algorithm_id, "dan_any.plugin.script-convert")
  assert_eq(report.algorithm_version, "1")
  let req2 = @v3.PluginRequest::read(
    @lib.BytesReader::from_bytes(sc_to_bytes(req)),
  )
  assert_eq(req2.plugin_id, req.plugin_id)
  assert_eq(req2.method_, req.method_)
  assert_eq(req2.payload, req.payload)
  assert_eq(req2.config, req.config)
  // 空 config 使用默认方向 UNSPECIFIED，不转换。
  let empty_cfg_resp = run_plugin({
    ..req,
    config: sc_to_bytes(@v3.ScriptConvertConfig::default()),
  })
  assert_eq(empty_cfg_resp.status, @v3.PluginStatus::PLUGIN_STATUS_OK)
  let empty_report = @v3.ScriptConvertReport::read(
    @lib.BytesReader::from_bytes(empty_cfg_resp.report),
  )
  assert_eq(empty_report.converted_count, 0U)
}

///|
test "词表完整性：无空键、无重复键、长度覆盖高频词表" {
  assert_true(s2t_phrases.length() >= 1000)
  assert_true(t2s_phrases.length() >= 200)
  let seen_s2t : Map[String, Bool] = Map([])
  for (from, to) in s2t_phrases {
    assert_true(from.length() > 0)
    assert_true(to.length() > 0)
    assert_true(!seen_s2t.contains(from))
    seen_s2t[from] = true
  }
  let seen_t2s : Map[String, Bool] = Map([])
  for (from, to) in t2s_phrases {
    assert_true(from.length() > 0)
    assert_true(to.length() > 0)
    assert_true(!seen_t2s.contains(from))
    seen_t2s[from] = true
  }
  assert_eq(seen_s2t.get("里面"), Some(true))
  assert_eq(seen_t2s.get("記憶體"), Some(true))
}

///|
test "短语消歧：一字多繁按词定形，不误伤同字他词" {
  let cfg = sc_trad_config()
  assert_eq(convert_text("家里", cfg), "家裡")
  assert_eq(convert_text("公里", cfg), "公里")
  assert_eq(convert_text("里程", cfg), "里程")
  assert_eq(convert_text("头发", cfg), "頭髮")
  assert_eq(convert_text("出发", cfg), "出發")
  assert_eq(convert_text("发型", cfg), "髮型")
  assert_eq(convert_text("后面", cfg), "後面")
  assert_eq(convert_text("皇后", cfg), "皇后")
  assert_eq(convert_text("干净", cfg), "乾淨")
  assert_eq(convert_text("干嘛", cfg), "幹嘛")
  assert_eq(convert_text("饼干", cfg), "餅乾")
  assert_eq(convert_text("一只", cfg), "一隻")
  assert_eq(convert_text("只有", cfg), "只有")
  assert_eq(convert_text("拉面", cfg), "拉麵")
  assert_eq(convert_text("方便面", cfg), "泡麵")
  assert_eq(convert_text("面条", cfg), "麵條")
  assert_eq(convert_text("画面", cfg), "畫面")
  assert_eq(convert_text("表面", cfg), "表面")
  assert_eq(convert_text("松树", cfg), "松樹")
  assert_eq(convert_text("放松", cfg), "放鬆")
  assert_eq(convert_text("台湾", cfg), "台灣")
  assert_eq(convert_text("舞台", cfg), "舞台")
  assert_eq(convert_text("后台", cfg), "後台")
  assert_eq(convert_text("台词", cfg), "台詞")
  assert_eq(convert_text("联系", cfg), "聯繫")
  assert_eq(convert_text("系列", cfg), "系列")
  assert_eq(convert_text("日历", cfg), "日曆")
  assert_eq(convert_text("历史", cfg), "歷史")
  assert_eq(convert_text("闹钟", cfg), "鬧鐘")
  assert_eq(convert_text("钟情", cfg), "鍾情")
  assert_eq(convert_text("复习", cfg), "複習")
  assert_eq(convert_text("恢复", cfg), "恢復")
  assert_eq(convert_text("回复", cfg), "回覆")
  assert_eq(convert_text("制作", cfg), "製作")
  assert_eq(convert_text("制造", cfg), "製造")
  assert_eq(convert_text("准备", cfg), "準備")
  assert_eq(convert_text("批准", cfg), "批准")
  assert_eq(convert_text("采用", cfg), "採用")
  assert_eq(convert_text("精彩", cfg), "精彩")
  assert_eq(convert_text("冲动", cfg), "衝動")
  assert_eq(convert_text("北斗", cfg), "北斗")
  assert_eq(convert_text("伙伴", cfg), "夥伴")
  assert_eq(convert_text("伙食", cfg), "伙食")
  assert_eq(convert_text("丑陋", cfg), "醜陋")
  assert_eq(convert_text("小丑", cfg), "小丑")
  assert_eq(convert_text("五谷", cfg), "五穀")
  assert_eq(convert_text("山谷", cfg), "山谷")
  assert_eq(convert_text("心脏", cfg), "心臟")
  assert_eq(convert_text("肮脏", cfg), "骯髒")
  assert_eq(convert_text("标签", cfg), "標籤")
  assert_eq(convert_text("卷发", cfg), "捲髮")
  assert_eq(convert_text("试卷", cfg), "試卷")
  assert_eq(convert_text("老板", cfg), "老闆")
  assert_eq(convert_text("木板", cfg), "木板")
  assert_eq(convert_text("了解", cfg), "瞭解")
  assert_eq(convert_text("涉及", cfg), "涉及")
  assert_eq(
    convert_text("家里有只猫，公里数不多", cfg),
    "家裡有隻貓，公里數不多",
  )
}

///|
test "最长匹配：多字词优先于短词与单字" {
  let cfg = sc_trad_config()
  assert_eq(convert_text("方便面", cfg), "泡麵")
  assert_eq(convert_text("操作系统", cfg), "作業系統")
  assert_eq(convert_text("数据库", cfg), "資料庫")
  assert_eq(convert_text("分辨率", cfg), "解析度")
  assert_eq(convert_text("自定义词条", cfg), "自定義詞條")
  assert_eq(convert_text("可视化界面", cfg), "可視化介面")
}

///|
test "陆台港高频词：简转繁与繁转简双向词汇映射" {
  let t = sc_trad_config()
  assert_eq(
    convert_text("软件视频内存鼠标屏幕网络默认缓存", t),
    "軟件視頻記憶體滑鼠螢幕網路預設快取",
  )
  assert_eq(
    convert_text("服务器文件程序加载刷新链接插件", t),
    "伺服器檔案程式載入重新整理連結外掛",
  )
  assert_eq(
    convert_text("全屏画质异步线程函数变量数组", t),
    "全螢幕畫質非同步執行緒函式變數陣列",
  )
  assert_eq(
    convert_text("哈希证书权限令牌调试日志", t),
    "雜湊憑證權限權杖除錯日誌",
  )
  let s = sc_simp_config()
  assert_eq(
    convert_text("軟體視頻記憶體滑鼠螢幕網路預設快取", s),
    "软件视频内存鼠标屏幕网络默认缓存",
  )
  assert_eq(
    convert_text("伺服器檔案程式載入重新整理連結外掛", s),
    "服务器文件程序加载刷新链接插件",
  )
  assert_eq(
    convert_text("全螢幕畫質非同步執行緒函式變數陣列", s),
    "全屏画质异步线程函数变量数组",
  )
  assert_eq(
    convert_text("雜湊憑證權限權杖除錯日誌", s),
    "哈希证书权限令牌调试日志",
  )
  assert_eq(
    convert_text("部落客實況主按讚重播", s),
    "博主主播点赞回放",
  )
  assert_eq(convert_text("高畫質 unicode", s), "高清 unicode")
}

///|
test "custom_entries 优先级：覆盖内置词条与字表且替换结果不再重扫" {
  let override_phrase : @v3.ScriptConvertConfig = {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_TRADITIONAL,
    custom_entries: [
      { from: "视频", to: "video", },
      { from: "软件", to: "Software", },
      { from: "里面", to: "公里", },
    ],
  }
  assert_eq(
    convert_text("视频软件里面", override_phrase),
    "videoSoftware公里",
  )
  let override_simp : @v3.ScriptConvertConfig = {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_SIMPLIFIED,
    custom_entries: [
      { from: "裡面", to: "inside", },
      { from: "動", to: "dong", },
    ],
  }
  assert_eq(convert_text("裡面動畫", override_simp), "insidedong画")
  let longest : @v3.ScriptConvertConfig = {
    direction: @v3.ScriptConvertDirection::SCRIPT_CONVERT_TO_TRADITIONAL,
    custom_entries: [
      { from: "内存", to: "MEM", },
      { from: "内存条", to: "RAM", },
    ],
  }
  assert_eq(convert_text("内存条与内存", longest), "RAM與MEM")
}
