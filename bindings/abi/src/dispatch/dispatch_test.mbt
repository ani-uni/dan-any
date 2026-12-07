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

test "FRAMES import session lifecycle" {
  let cfg : @abiv1.ImportConfig = {
    ..@abiv1.ImportConfig::default(),
    adapter_id: "unknown.adapter",
    output: @abiv1.IMPORT_OUTPUT_FRAMES,
  }
  let opened = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_OPEN,
    import_config: Some(cfg),
  })
  assert_eq(opened.status, 0)
  let h = match opened.import_handle {
    Some(v) => v
    None => abort("OPEN 应返回 handle")
  }

  let pushed = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_PUSH,
    import_handle: h,
    import_chunk: b"hello",
  })
  assert_eq(pushed.status, 0)

  let finished = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_FINISH,
    import_handle: h,
  })
  // 未注册 adapter：FINISH 设置错误并以结构化状态返回。
  assert_true(finished.status < 0)

  let closed = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_CLOSE,
    import_handle: h,
  })
  assert_eq(closed.status, 0)
}

test "import ABI unknown handle" {
  let r = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_PUSH,
    import_handle: 999999U,
    import_chunk: b"x",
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

///| 导入组件：返回一条记录 + 一份与（去帧后的）输入相同的源附件（会话应剥离）。
fn import_test_component(payload : Bytes) -> Bytes? {
  // component_caller 的帧：u32_be(id_len) + id + u64_be(seed) + input；真实适配器组件同样先 unframe。
  let id_len = (payload[0].to_int() << 24) | (payload[1].to_int() << 16) |
    (payload[2].to_int() << 8) |
    payload[3].to_int()
  let input = Bytes::from_iter(payload[4 + id_len + 8:].to_array().iter())
  let data : @v3.Danmaku = {
    time: Some({ position_ms: 1000U, duration_ms: None }),
    author: None,
    classification: None,
    appearance: None,
    content: Some({ body: @v3.DanmakuContent_Body::Text("hello") }),
    send_time: None,
  }
  let batch : @v3.ImportBatch = {
    records: [{ id: "r1", data: Some(data), content_digest: None }],
    origins: [],
    origin_links: [],
    attachments: [
      { sha256: Bytes::make(32, b'\x00'), data: input },
    ],
    preservation: None,
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
  let buf : Buffer = Buffer()
  let r : Result[Unit, Error] = try {
    batch.write(buf)
    Ok(())
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => Some(buf.to_bytes())
    Err(_) => None
  }
}

///|
test "import ABI：OPEN→PUSH→FINISH→PULL→CLOSE，输出完整 batch 且剥离源附件" {
  @progress.clear_run()
  @dispatch.register_component("test.import", import_test_component)
  let opened = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_OPEN,
    import_config: Some({
      ..@abiv1.ImportConfig::default(),
      adapter_id: "test.import",
      total_bytes: 4UL,
    }),
  })
  assert_eq(opened.status, 0)
  let h = match opened.import_handle {
    Some(v) => v
    None => abort("OPEN 应返回 import_handle")
  }
  let pushed = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_PUSH,
    import_handle: h,
    import_chunk: b"a\nb",
  })
  assert_eq(pushed.status, 0)
  let finished = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_FINISH,
    import_handle: h,
  })
  assert_eq(finished.status, 0)
  assert_eq(finished.import_record_count, Some(1U))
  assert_eq(finished.import_done, Some(false))
  let pulled = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_PULL,
    import_handle: h,
    import_max_bytes: 0U,
  })
  assert_eq(pulled.status, 0)
  let out = match pulled.import_output {
    Some(v) => v
    None => abort("PULL 应返回输出")
  }
  let batch = try @v3.ImportBatch::read(@lib.BytesReader::from_bytes(out)) catch {
    e => abort("ImportBatch 解码失败: \{e}")
  }
  assert_eq(batch.records.length(), 1)
  assert_eq(batch.attachments.length(), 0)
  let closed = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_CLOSE,
    import_handle: h,
  })
  assert_eq(closed.status, 0)
}

///|
test "import ABI：FRAMES 模式输出非空帧流" {
  @progress.clear_run()
  let opened = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_OPEN,
    import_config: Some({
      ..@abiv1.ImportConfig::default(),
      adapter_id: "test.import",
      output: @abiv1.IMPORT_OUTPUT_FRAMES,
    }),
  })
  let h = match opened.import_handle {
    Some(v) => v
    None => abort("OPEN 应返回 import_handle")
  }
  ignore(call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_PUSH,
    import_handle: h,
    import_chunk: b"x",
  }))
  let finished = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_FINISH,
    import_handle: h,
  })
  assert_eq(finished.status, 0)
  let pulled = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_PULL,
    import_handle: h,
    import_max_bytes: 0U,
  })
  let out = match pulled.import_output {
    Some(v) => v
    None => abort("PULL 应返回输出")
  }
  assert_true(out.length() > 0)
  ignore(call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_CLOSE,
    import_handle: h,
  }))
}

///|
test "import ABI：未知 handle 返回错误" {
  let pushed = call({
    ..@abiv1.Request::default(),
    op: @abiv1.OP_IMPORT_PUSH,
    import_handle: 999999U,
    import_chunk: b"x",
  })
  assert_true(pushed.status < 0)
}
