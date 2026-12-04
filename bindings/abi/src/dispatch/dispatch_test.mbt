// 会话式 ABI 测试：OPEN → PUSH → FINISH → PULL → CLOSE。

fn call(req : @abiv1.Request) -> @abiv1.Response {
  let buf : Buffer = Buffer()
  let w : Result[Unit, Error] = try {
    req.write(buf)
    Ok(())
  } catch {
    e => Err(e)
  }
  match w {
    Err(_) => abort("req 编码失败")
    Ok(_) => ()
  }
  let bytes = @dispatch.handle_request(buf.to_bytes())
  try @abiv1.Response::read(@lib.BytesReader::from_bytes(bytes)) catch {
    e => abort("resp 解码失败: \{e}")
  }
}

test "stream ABI session lifecycle" {
  let cfg : @abiv1.StreamConfig = {
    ..@abiv1.StreamConfig::default(),
    adapter_id: "unknown.adapter",
  }
  let opened = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_STREAM_OPEN,
    stream_config: Some(cfg),
  })
  assert_eq(opened.status, 0)
  let h = match opened.stream_handle {
    Some(v) => v
    None => abort("OPEN 应返回 handle")
  }

  let pushed = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_STREAM_PUSH,
    stream_handle: h,
    stream_chunk: b"hello",
  })
  assert_eq(pushed.status, 0)

  let finished = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_STREAM_FINISH,
    stream_handle: h,
  })
  // 未注册 adapter：FINISH 设置错误并以结构化状态返回。
  assert_true(finished.status < 0)

  let closed = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_STREAM_CLOSE,
    stream_handle: h,
  })
  assert_eq(closed.status, 0)
}

test "stream ABI unknown handle" {
  let r = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_STREAM_PUSH,
    stream_handle: 999999U,
    stream_chunk: b"x",
  })
  assert_true(r.status < 0)
}

///|
test "OP_ENV_SET：写 env 后可读出" {
  let resp = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_ENV_SET,
    env_entries: [
      { key: "TZ", value: b"UTC" },
      { key: "TZ_OFFSET_SECONDS", value: b"28800" },
    ],
  })
  assert_eq(resp.status, 0)
  assert_eq(@hostenv.get_env_string("TZ"), Some("UTC"))
  assert_eq(@hostenv.get_env_string("TZ_OFFSET_SECONDS"), Some("28800"))
  @hostenv.clear_env()
}
