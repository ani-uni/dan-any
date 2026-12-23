// script_convert 共享引擎测试：OpenCC 标准单字表、正字消歧、可选地区词与自定义词条优先级。

///|
test "字表完整性：主表与扩展表等长且键唯一" {
  assert_eq(bij_simp.char_length(), bij_trad.char_length())
  assert_eq(s2t_extra_simp.char_length(), s2t_extra_trad.char_length())
  assert_eq(t2s_extra_trad.char_length(), t2s_extra_simp.char_length())
  assert_true(bij_simp.char_length() >= 2500)
  let seen_s : Map[Char, Bool] = Map([])
  for c in bij_simp {
    assert_true(!seen_s.contains(c))
    seen_s[c] = true
  }
  for c in s2t_extra_simp {
    assert_true(!seen_s.contains(c))
    seen_s[c] = true
  }
  let seen_t : Map[Char, Bool] = Map([])
  for c in bij_trad {
    assert_true(!seen_t.contains(c))
    seen_t[c] = true
  }
  for c in t2s_extra_trad {
    assert_true(!seen_t.contains(c))
    seen_t[c] = true
  }
}

///|
fn check_packed(packed : String) -> Int raise {
  let seen : Map[String, Bool] = Map([])
  let mut count = 0
  for item_view in packed.split("|") {
    let item = item_view.to_owned()
    match item.find("=") {
      Some(eq) => {
        let from = item[:eq].to_owned()
        let to = item[eq + 1:].to_owned()
        assert_true(from.length() > 0)
        assert_true(to.length() > 0)
        assert_true(!seen.contains(from))
        seen[from] = true
        count += 1
      }
      None => fail("invalid packed phrase entry: \{item}")
    }
  }
  count
}

///|
test "打包词表完整性：无空键、无重复键" {
  assert_true(check_packed(s2t_ortho_packed) >= 400)
  assert_true(check_packed(t2s_ortho_packed) >= 40)
  assert_true(check_packed(s2t_regional_packed) >= 100)
  assert_true(check_packed(t2s_regional_packed) >= 100)
}

///|
test "OpenCC 标准单字修复：无古字异体误映射，默认不改地区术语" {
  assert_eq(to_traditional("里"), "裡")
  assert_eq(to_traditional("为"), "為")
  assert_eq(to_traditional("真"), "真")
  assert_eq(to_traditional("众"), "眾")
  assert_eq(to_traditional("启"), "啟")
  assert_eq(to_traditional("峰"), "峰")
  assert_eq(to_traditional("群"), "群")
  assert_eq(to_traditional("床"), "床")
  assert_eq(to_traditional("面"), "面")
  assert_eq(
    to_traditional("真的为什么群众启动山峰床上面前"),
    "真的為什麼群眾啟動山峰床上面前",
  )
  assert_eq(to_traditional("来看能不能发弹幕"), "來看能不能發彈幕")
  assert_eq(to_traditional("软件"), "軟件")
  assert_eq(to_simplified("記憶體"), "记忆体")
  assert_eq(to_simplified("蓋亞記憶體"), "盖亚记忆体")
  assert_eq(to_simplified("軟體"), "软体")
  assert_eq(to_simplified("軟體", regional=true), "软件")
  assert_eq(to_simplified("日本語"), "日本语")
  assert_eq(to_simplified("來看能不能發彈幕"), "来看能不能发弹幕")
  assert_eq(to_simplified("裡裏為爲眞眾衆啟啓峯羣牀麪麵"), "里里为为真众众启启峰群床面面")
}

///|
test "方向与便捷入口：Unspecified 原样返回，双向单字映射" {
  assert_eq(convert_text("動畫彈幕", Unspecified), "動畫彈幕")
  assert_eq(
    convert_text("動畫彈幕", Unspecified, custom_entries=[("動畫", "x")]),
    "動畫彈幕",
  )
  assert_eq(
    to_simplified("動畫彈幕視頻國學時說會歡樂體"),
    "动画弹幕视频国学时说会欢乐体",
  )
  assert_eq(to_simplified("裡髮乾臺鐘麵"), "里发干台钟面")
  assert_eq(
    to_traditional("动画弹幕视频国学时说会欢乐体"),
    "動畫彈幕視頻國學時說會歡樂體",
  )
  assert_eq(to_traditional("你好，世界！123 ABC"), "你好，世界！123 ABC")
}

///|
test "短语消歧：默认一字多繁按词定形，不误伤同字他词" {
  assert_eq(to_traditional("家里"), "家裡")
  assert_eq(to_traditional("公里"), "公里")
  assert_eq(to_traditional("头发"), "頭髮")
  assert_eq(to_traditional("出发"), "出發")
  assert_eq(to_traditional("发型"), "髮型")
  assert_eq(to_traditional("干净"), "乾淨")
  assert_eq(to_traditional("干嘛"), "幹嘛")
  assert_eq(to_traditional("饼干"), "餅乾")
  assert_eq(to_traditional("一只"), "一隻")
  assert_eq(to_traditional("只有"), "只有")
  assert_eq(to_traditional("拉面"), "拉麵")
  assert_eq(to_traditional("面条"), "麵條")
  assert_eq(to_traditional("画面"), "畫面")
  assert_eq(to_traditional("台湾"), "台灣")
  assert_eq(to_traditional("舞台"), "舞台")
  assert_eq(to_traditional("后台"), "後台")
  assert_eq(to_traditional("台词"), "台詞")
  assert_eq(to_traditional("联系"), "聯繫")
  assert_eq(to_traditional("系列"), "系列")
  assert_eq(to_traditional("日历"), "日曆")
  assert_eq(to_traditional("历史"), "歷史")
  assert_eq(to_traditional("闹钟"), "鬧鐘")
  assert_eq(to_traditional("钟情"), "鍾情")
  assert_eq(to_traditional("复习"), "複習")
  assert_eq(to_traditional("恢复"), "恢復")
  assert_eq(to_traditional("回复"), "回覆")
  assert_eq(to_traditional("制作"), "製作")
  assert_eq(to_traditional("制造"), "製造")
  assert_eq(to_traditional("采用"), "採用")
  assert_eq(to_traditional("伙伴"), "夥伴")
  assert_eq(to_traditional("伙食"), "伙食")
  assert_eq(to_traditional("丑陋"), "醜陋")
  assert_eq(to_traditional("小丑"), "小丑")
  assert_eq(to_traditional("卷发"), "捲髮")
  assert_eq(to_traditional("试卷"), "試卷")
  assert_eq(to_traditional("老板"), "老闆")
  assert_eq(to_traditional("木板"), "木板")
  assert_eq(to_traditional("了解"), "瞭解")
  assert_eq(
    to_traditional("家里有只猫，公里数不多"),
    "家裡有隻貓，公里數不多",
  )
  assert_eq(to_simplified("瞭解反覆回覆藉酒消愁"), "了解反复回复借酒消愁")
}

///|
test "可选地区词（regional=true）：陆台港科技与日常术语双向互译" {
  assert_eq(to_traditional("方便面"), "方便麵")
  assert_eq(to_traditional("方便面", regional=true), "泡麵")
  assert_eq(to_traditional("操作系统", regional=true), "作業系統")
  assert_eq(to_traditional("数据库", regional=true), "資料庫")
  assert_eq(to_traditional("分辨率", regional=true), "解析度")
  assert_eq(to_traditional("可视化界面", regional=true), "可視化介面")
  assert_eq(
    to_traditional("软件视频内存鼠标屏幕网络默认缓存", regional=true),
    "軟體視訊記憶體滑鼠螢幕網路預設快取",
  )
  assert_eq(
    to_traditional("服务器文件程序加载刷新链接插件", regional=true),
    "伺服器檔案程式載入重新整理連結外掛",
  )
  assert_eq(
    to_traditional("全屏画质异步线程函数变量数组", regional=true),
    "全螢幕畫質非同步執行緒函式變數陣列",
  )
  assert_eq(
    to_traditional("哈希证书权限令牌调试日志", regional=true),
    "雜湊憑證權限權杖除錯日誌",
  )
  assert_eq(
    to_simplified("軟體視頻記憶體滑鼠螢幕網路預設快取", regional=true),
    "软件视频内存鼠标屏幕网络默认缓存",
  )
  assert_eq(
    to_simplified("伺服器檔案程式載入重新整理連結外掛", regional=true),
    "服务器文件程序加载刷新链接插件",
  )
  assert_eq(
    to_simplified("全螢幕畫質非同步執行緒函式變數陣列", regional=true),
    "全屏画质异步线程函数变量数组",
  )
  assert_eq(
    to_simplified("雜湊憑證權限權杖除錯日誌", regional=true),
    "哈希证书权限令牌调试日志",
  )
  assert_eq(
    to_simplified("部落客實況主按讚重播", regional=true),
    "博主主播点赞回放",
  )
  assert_eq(to_simplified("高畫質 unicode", regional=true), "高清 unicode")
}

///|
test "自定义词条：优先于内置词条与字表且替换结果不再重扫" {
  assert_eq(
    to_traditional("视频软件里面", custom_entries=[
      ("视频", "video"),
      ("软件", "Software"),
      ("里面", "公里"),
    ]),
    "videoSoftware公里",
  )
  assert_eq(
    to_simplified("裡面動畫", custom_entries=[
      ("裡面", "inside"),
      ("動", "dong"),
    ]),
    "insidedong画",
  )
  assert_eq(
    to_traditional("内存条与内存", custom_entries=[
      ("内存", "MEM"),
      ("内存条", "RAM"),
    ]),
    "RAM與MEM",
  )
  assert_eq(
    to_simplified("視頻視頻", custom_entries=[
      ("視頻", "视频"),
      ("視頻", "应忽略"),
      ("", "应忽略"),
      ("ABC", "ABC"),
    ]),
    "视频视频",
  )
  assert_eq(to_simplified("ABC", custom_entries=[("ABC", "ABC")]), "ABC")
}
