// script_convert 共享引擎测试：字表完整性、消歧、地区术语与自定义词条优先级。

///|
test "字表完整性：TRAD/SIMP 等长且主表与变体表键唯一" {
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
test "词表完整性：无空键、无重复键与双向覆盖" {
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
test "方向与便捷入口：Unspecified 原样返回，双向单字映射" {
  assert_eq(convert_text("動畫彈幕", Unspecified), "動畫彈幕")
  assert_eq(convert_text("動畫彈幕", Unspecified, custom_entries=[("動畫", "x")]), "動畫彈幕")
  assert_eq(to_simplified("動畫彈幕視頻國學時說會歡樂體"), "动画弹幕视频国学时说会欢乐体")
  assert_eq(to_simplified("裡髮乾臺鐘麵"), "里发干台钟面")
  assert_eq(to_traditional("动画弹幕视频国学时说会欢乐体"), "動畫彈幕視頻國學時說會歡樂體")
  assert_eq(to_traditional("你好，世界！123 ABC"), "你好，世界！123 ABC")
}

///|
test "短语消歧：一字多繁按词定形，不误伤同字他词" {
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
  assert_eq(to_traditional("方便面"), "泡麵")
  assert_eq(to_traditional("面条"), "麵條")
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
  assert_eq(to_traditional("家里有只猫，公里数不多"), "家裡有隻貓，公里數不多")
}

///|
test "最长匹配：多字词优先于短词与单字" {
  assert_eq(to_traditional("方便面"), "泡麵")
  assert_eq(to_traditional("操作系统"), "作業系統")
  assert_eq(to_traditional("数据库"), "資料庫")
  assert_eq(to_traditional("分辨率"), "解析度")
  assert_eq(to_traditional("自定义词条"), "自定義詞條")
  assert_eq(to_traditional("可视化界面"), "可視化介面")
}

///|
test "陆台港科技与弹幕词：双向词汇映射" {
  assert_eq(
    to_traditional("软件视频内存鼠标屏幕网络默认缓存"),
    "軟件視頻記憶體滑鼠螢幕網路預設快取",
  )
  assert_eq(
    to_traditional("服务器文件程序加载刷新链接插件"),
    "伺服器檔案程式載入重新整理連結外掛",
  )
  assert_eq(
    to_traditional("全屏画质异步线程函数变量数组"),
    "全螢幕畫質非同步執行緒函式變數陣列",
  )
  assert_eq(
    to_traditional("哈希证书权限令牌调试日志"),
    "雜湊憑證權限權杖除錯日誌",
  )
  assert_eq(
    to_simplified("軟體視頻記憶體滑鼠螢幕網路預設快取"),
    "软件视频内存鼠标屏幕网络默认缓存",
  )
  assert_eq(
    to_simplified("伺服器檔案程式載入重新整理連結外掛"),
    "服务器文件程序加载刷新链接插件",
  )
  assert_eq(
    to_simplified("全螢幕畫質非同步執行緒函式變數陣列"),
    "全屏画质异步线程函数变量数组",
  )
  assert_eq(
    to_simplified("雜湊憑證權限權杖除錯日誌"),
    "哈希证书权限令牌调试日志",
  )
  assert_eq(to_simplified("部落客實況主按讚重播"), "博主主播点赞回放")
  assert_eq(to_simplified("高畫質 unicode"), "高清 unicode")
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
    to_simplified("裡面動畫", custom_entries=[("裡面", "inside"), ("動", "dong")]),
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
