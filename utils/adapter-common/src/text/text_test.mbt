///|
test "content_text：Text / Native UTF-8 / 其它形态" {
  assert_eq(@text.content_text(None), "")
  assert_eq(
    @text.content_text(Some({ body: @v3.DanmakuContent_Body::Text("hello"), })),
    "hello",
  )
  let bytes : Bytes = Bytes::from_array([228, 189, 160, 229, 165, 189])
  assert_eq(
    @text.content_text(Some({ body: @v3.DanmakuContent_Body::Native(bytes), })),
    "你好",
  )
}
