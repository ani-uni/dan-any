///|
fn adv_payload() -> String {
  "[0.4,0.99,\"1-1\",4.5,\"为了那个傻傻的放电妹\",0,0,0.4,0.01,3700,0,true,\"幼圆\",1]"
}

///|
fn bas_payload() -> String {
  "def text t1_2 {\n    content = \"朧深に隠れた　焦燥\"\n    fontSize = 2.8%\n    fontFamily = \"微软雅黑\"\n    x = 50%\n    y = 90%\n    alpha = 1\n    color = 0xff99ff\n    bold = 1\n    strokeWidth = 1\n}\nset t1_2 {alpha = 1} 5200ms\nthen set t1_2 {alpha = 0} 1000ms\n\n\ndef text t1_21 {\n    content = \"藏身于朦胧月夜中的焦虑\"\n    fontSize = 16\n    color = 0x3300ff\n    bold = 0\n}"
}

///|
fn input_of(mode : Int?, payload : String) -> @adapter_api.NativeDowngradeInput {
  let extensions : Array[@v3.ExtensionPayload] = match mode {
    Some(m) => [
      {
        platform: BILI_PLATFORM,
        payload_type: "bili.origin_mode",
        version: 1U,
        data: @utf8.encode("{\"mode\":\{m},\"pool\":0}"),
      },
    ]
    None => []
  }
  { payload: @utf8.encode(payload), extensions }
}

///|
fn block_texts(r : @adapter_api.NativeDowngradeResult?) -> Array[String] {
  match r {
    Some(v) => v.blocks.map(b => b.text)
    None => ["<none>"]
  }
}

///|
test "mode 7 JSON 数组：取 [4] 文本" {
  let r = downgrade_native(input_of(Some(7), adv_payload()))
  assert_eq(block_texts(r), ["为了那个傻傻的放电妹"])
  let block = r.unwrap().blocks[0]
  assert_eq(block.size_px, None)
  assert_eq(block.color_argb, None)
}

///|
test "mode 7 含多行文本原样保留" {
  let r = downgrade_native(
    input_of(Some(7), "[0,0,\"1-1\",6,\"上条当麻\\n御坂美琴\",0,0,0,0.99,2400,0,true,\"微软雅黑\",1]"),
  )
  assert_eq(block_texts(r), ["上条当麻\n御坂美琴"])
}

///|
test "mode 7 数组长度不足或文本非字符串：None" {
  assert_true(downgrade_native(input_of(Some(7), "[0,0,\"1-1\",6]")) is None)
  assert_true(
    downgrade_native(input_of(Some(7), "[0,0,\"1-1\",6,42,0,0,0,0,0,0,true,\"x\",1]")) is None,
  )
  assert_true(downgrade_native(input_of(Some(7), "not json")) is None)
}

///|
test "mode 9 BAS：按 def 顺序提取全部 text 对象，含样式" {
  let r = downgrade_native(input_of(Some(9), bas_payload())).unwrap()
  assert_eq(block_texts(Some(r)), ["朧深に隠れた　焦燥", "藏身于朦胧月夜中的焦虑"])
  // 百分比字号不映射；绝对像素字号映射
  assert_eq(r.blocks[0].size_px, None)
  assert_eq(r.blocks[1].size_px, Some(16U))
  assert_eq(r.blocks[0].color_argb, Some(0xFFFF99FFU))
  assert_eq(r.blocks[1].color_argb, Some(0xFF3300FFU))
  assert_eq(r.blocks[0].bold, Some(true))
  assert_eq(r.blocks[1].bold, Some(false))
}

///|
test "mode 9 BAS：字符串内的 // 与转义引号不被破坏" {
  let src =
    #|def text t {
    #|    content = "http://example.com/a \"quoted\" \\ end"
    #|    color = 0x0080ff // trailing comment
    #|}
    #|
  let r = downgrade_native(input_of(Some(9), src)).unwrap()
  assert_eq(block_texts(Some(r)), ["http://example.com/a \"quoted\" \\ end"])
  assert_eq(r.blocks[0].color_argb, Some(0xFF0080FFU))
}

///|
test "mode 9 BAS：无 text 对象或 content 非字符串：None" {
  assert_true(downgrade_native(input_of(Some(9), "def button b { target = \"av\" }")) is None)
  assert_true(downgrade_native(input_of(Some(9), "def text t { content = 42 }")) is None)
  assert_true(downgrade_native(input_of(Some(9), "")) is None)
}

///|
test "mode 8 代码弹幕：无可展示文字，None" {
  assert_true(downgrade_native(input_of(Some(8), "trace(\"bye bye\");")) is None)
}

///|
test "无原始 mode：按载荷形态回退识别" {
  let adv = block_texts(downgrade_native(input_of(None, adv_payload())))
  assert_eq(adv, ["为了那个傻傻的放电妹"])
  let bas = block_texts(downgrade_native(input_of(None, bas_payload())))
  assert_eq(bas, ["朧深に隠れた　焦燥", "藏身于朦胧月夜中的焦虑"])
  assert_true(
    downgrade_native(input_of(None, "trace(\"bye bye\");")) is None,
  )
}

///|
test "非法 UTF-8 载荷：None" {
  let input : @adapter_api.NativeDowngradeInput = {
    payload: Bytes::from_array([0xFF, 0xFE, 0xFD]),
    extensions: [],
  }
  assert_true(downgrade_native(input) is None)
}


