///|
fn write_frame_u16(buf : Buffer, v : Int32) -> Unit {
  buf.write_byte((v & 0xFF).to_byte())
  buf.write_byte(((v >> 8) & 0xFF).to_byte())
}

///|
fn write_frame_u32(buf : Buffer, v : Int32) -> Unit {
  buf.write_byte((v & 0xFF).to_byte())
  buf.write_byte(((v >> 8) & 0xFF).to_byte())
  buf.write_byte(((v >> 16) & 0xFF).to_byte())
  buf.write_byte(((v >> 24) & 0xFF).to_byte())
}

///|
fn pack_frame(a : String, b : String, opts : Bytes, payload : Bytes) -> Bytes {
  let ab = @utf8.encode(a)
  let bb = @utf8.encode(b)
  let buf = Buffer(
    capacity=16 + ab.length() + bb.length() + opts.length() + payload.length(),
  )
  write_frame_u16(buf, ab.length())
  buf.write_bytesview(ab[:])
  write_frame_u16(buf, bb.length())
  buf.write_bytesview(bb[:])
  write_frame_u32(buf, opts.length())
  buf.write_bytesview(opts[:])
  buf.write_bytesview(payload[:])
  buf.to_bytes()
}

///|
test "lite abi v2 process, align, watermark and transcode ops" {
  assert_eq(LITE_ABI_VERSION, 2)
  let recs = [
    @model.LiteRecord::new(id="1", position_ms=1000U, text="hi", like_count=3),
    @model.LiteRecord::new(id="2", position_ms=1000U, text="hi", like_count=4),
  ]
  let soa = encode_soa(recs)
  let processed = process_soa(
    soa,
    @utf8.encode("dedupe=true\nappend_count_suffix=true\naggregate_likes=true\n"),
  )
  let recs2 = decode_soa(processed)
  assert_eq(recs2.length(), 1)
  assert_eq(recs2[0].text, "hi\u{200A}x\u{200A}2")
  assert_eq(recs2[0].like_count, 7)

  let b0 = encode_soa([
    @model.LiteRecord::new(id="a", position_ms=1000U, text="hello"),
  ])
  let b1 = encode_soa([
    @model.LiteRecord::new(id="b", position_ms=6000U, text="hello"),
  ])
  let packed = Buffer()
  write_frame_u32(packed, 2)
  write_frame_u32(packed, b0.length())
  packed.write_bytesview(b0[:])
  write_frame_u32(packed, b1.length())
  packed.write_bytesview(b1[:])
  match
    align_merge_packed(packed.to_bytes(), @utf8.encode("reference_index=0\n")) {
    Ok(aligned) => {
      let rs = decode_soa(aligned)
      assert_eq(rs.length(), 2)
      assert_eq(rs[0].position_ms, 1000U)
      assert_eq(rs[1].position_ms, 1000U)
    }
    Err(e) => fail(e)
  }

  let wm = process_soa(
    soa,
    @utf8.encode(
      "watermark_text=水印\nwatermark_secret=secret-1234567890\nwatermark_interval_sec=30\nwatermark_first_sec=1\nwatermark_max=1\n",
    ),
  )
  let report = verify_watermark_soa(wm, "secret-1234567890", "")
  assert_true(report.contains("\"valid_count\":1"))
  let stripped = strip_watermark_soa(wm)
  let sr = decode_soa(stripped)
  assert_true(!sr[0].text.contains("\u{200B}"))
  assert_true(sr[0].text.contains("hi"))

  let transcode = handle_lite_op(
    3,
    pack_frame(
      "tencent-json",
      "tencent-json",
      @utf8.encode("dedupe=true\nappend_count_suffix=true\n"),
      @utf8.encode(
        "{\"barrage_list\":[{\"id\":\"1\",\"content\":\"hi\",\"time_offset\":\"1500\"},{\"id\":\"2\",\"content\":\"hi\",\"time_offset\":\"1500\"}]}",
      ),
    ),
  )
  match transcode {
    Ok(out) => {
      let s = @model.decode_utf8_lossy(out, 0, out.length())
      assert_true(s.contains("hi\u{200A}x\u{200A}2"))
    }
    Err(e) => fail(e)
  }
}

///|
fn ascii(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
fn lite_export(records : Array[@model.LiteRecord], target : String) -> Bytes {
  export_lite(records, target, b"").unwrap()
}

///|
fn import_soa(payload : Bytes, opts : String) -> Result[Bytes, String] {
  handle_lite_op(1, pack_frame("ddplay-json", "", ascii(opts), payload))
}

///|
test "lite import strips valid export marker and flags lossy reimport" {
  let marked = lite_export(
    [
      @model.LiteRecord::new(
        id="7",
        position_ms=1500U,
        text="hi",
        source_tag="bili",
        flags=4U,
      ),
      @model.LiteRecord::new(id="8", position_ms=2500U, text="yo"),
    ],
    "ddplay-json",
  )
  let marked_text = @model.decode_utf8_lossy(marked, 0, marked.length())
  assert_true(marked_text.contains("DANANY|1|\{@exporters.LITE_CLIENT_VERSION}|lite|ddplay-json|bili|"))
  for allow in ["", "allow_lossy_reimport=1\n"] {
    match import_soa(marked, allow) {
      Ok(soa) => {
        let records = decode_soa(soa)
        assert_eq(records.length(), 2)
        for r in records {
          assert_true(!r.text.contains("DANANY|"))
          assert_true((r.flags & @model.FLAG_LOSSY_REIMPORT) != 0U)
        }
        assert_eq(records[0].flags, @model.FLAG_LOSSY_REIMPORT)
        assert_eq(records[0].text, "hi")
      }
      Err(e) => fail(e)
    }
  }
  for allow in [false, true] {
    let records = import_lite_bytes(
      marked,
      "ddplay-json",
      allow_lossy_reimport=allow,
    ).unwrap()
    assert_eq(records.length(), 2)
    assert_true((records[1].flags & @model.FLAG_LOSSY_REIMPORT) != 0U)
  }
  assert_eq(@model.FLAG_LOSSY_REIMPORT, 16U)
}

///|
test "lite import rejects corrupted export marker unless allowed" {
  let corrupted = ascii(
    "{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"0.000,1,16777215,0\",\"m\":\"DANANY|1|3.5.1|lite|bili-xml|bili|deadbeef\"}]}",
  )
  match import_soa(corrupted, "") {
    Err(e) =>
      assert_eq(e, "lossy reimport rejected: corrupted dan-any export marker")
    Ok(_) => fail("expected rejection")
  }
  assert_true(import_lite_bytes(corrupted, "ddplay-json") is Err(_))
  match import_soa(corrupted, "allow_lossy_reimport=1\n") {
    Ok(soa) => {
      let records = decode_soa(soa)
      assert_eq(records.length(), 0)
    }
    Err(e) => fail(e)
  }
  match import_soa(corrupted, "allow_lossy_reimport=true\n") {
    Ok(_) => ()
    Err(e) => fail(e)
  }
  assert_true(import_soa(corrupted, "allow_lossy_reimport=0\n") is Err(_))
  assert_true(
    opts_allow_lossy_reimport(ascii("x=1\nallow_lossy_reimport=1\r\n")),
  )
  assert_true(!opts_allow_lossy_reimport(ascii("x=1\n")))
  assert_true(!opts_allow_lossy_reimport(b""))
}

///|
test "lite import leaves marker-free input untouched" {
  let plain = ascii(
    "{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"0.000,1,16777215,0\",\"m\":\"plain\"}]}",
  )
  let records = decode_soa(import_soa(plain, "").unwrap())
  assert_eq(records.length(), 1)
  assert_eq(records[0].flags, 0U)
  assert_eq(records[0].text, "plain")
  assert_true(
    import_lite_bytes(
      ascii(
        "{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"0.000,1,16777215,0\",\"m\":\"DANANY|is|not|a|marker\"}]}",
      ),
      "ddplay-json",
    )
    is Err(_),
  )
}

///|
test "lite transcode honours export marker on both sides" {
  let marked = lite_export(
    [@model.LiteRecord::new(id="7", position_ms=1500U, text="hi")],
    "ddplay-json",
  )
  match handle_lite_op(3, pack_frame("ddplay-json", "bili-xml", b"", marked)) {
    Ok(out) => {
      let text = @model.decode_utf8_lossy(out, 0, out.length())
      assert_true(text.contains("|lite|bili-xml|unknown|"))
      assert_eq(text.split("<d ").collect().length(), 3)
    }
    Err(e) => fail(e)
  }
  let corrupted = ascii(
    "{\"count\":1,\"comments\":[{\"cid\":1,\"p\":\"0.000,1,16777215,0\",\"m\":\"DANANY|1|3.5.1|lite|bili-xml|bili|deadbeef\"}]}",
  )
  let frame = pack_frame("ddplay-json", "bili-xml", b"", corrupted)
  assert_true(handle_lite_op(3, frame) is Err(_))
  match
    handle_lite_op(
      3,
      pack_frame(
        "ddplay-json",
        "bili-xml",
        ascii("lossy_marker=0\nallow_lossy_reimport=1\n"),
        corrupted,
      ),
    ) {
    Ok(out) => {
      let text = @model.decode_utf8_lossy(out, 0, out.length())
      assert_eq(text.split("<d ").collect().length(), 1)
    }
    Err(e) => fail(e)
  }
}

///|
test "lite op 9 process_soa_with_report frame roundtrip" {
  assert_eq(LITE_ABI_VERSION, 2)
  assert_eq(LITE_OP_PROCESS_SOA_WITH_REPORT, 9)
  let recs = [
    @model.LiteRecord::new(id="a", position_ms=1000U, text="hi", like_count=10),
    @model.LiteRecord::new(id="b", position_ms=1000U, text="spam", like_count=1),
    @model.LiteRecord::new(id="c", position_ms=1000U, text="hi", like_count=20),
  ]
  let soa = encode_soa(recs)
  let opts = ascii(
    "dedupe=true\nblocked_words=spam\nappend_count_suffix=true\naggregate_likes=true\n",
  )
  match handle_lite_op(9, pack_frame("", "", opts, soa)) {
    Ok(out) => {
      let expected_soa = encode_soa([
        @model.LiteRecord::new(
          id="a", position_ms=1000U, text="hi\u{200A}x\u{200A}2", like_count=30,
        ),
      ])
      let soa_len = read_u32_le(out, 0)
      assert_eq(soa_len, expected_soa.length())
      assert_eq(out, process_soa_with_report(soa, opts))
      let processed = decode_soa(out[4:4 + soa_len].to_owned())
      assert_eq(processed.length(), 1)
      assert_eq(processed[0].text, "hi\u{200A}x\u{200A}2")
      assert_eq(processed[0].like_count, 30)
      let report_json = @model.decode_utf8_lossy(out, 4 + soa_len, out.length())
      assert_true(report_json.contains("\"input_count\":3"))
      assert_true(report_json.contains("\"timeline_kept_count\":3"))
      assert_true(report_json.contains("\"filtered_count\":2"))
      assert_true(report_json.contains("\"grouped_count\":1"))
      assert_true(report_json.contains("\"output_count\":1"))
      assert_true(
        report_json.contains("\"pattern\":\"spam\",\"hit_count\":1,\"samples\":[\"spam\"]"),
      )
    }
    Err(e) => fail(e)
  }
}

///|
test "lite ops 10..13 analytics, script convert, align and curate batches" {
  assert_eq(LITE_OP_ANALYTICS, 10)
  assert_eq(LITE_OP_CONVERT_SCRIPT_SOA, 11)
  assert_eq(LITE_OP_ALIGN_BATCHES_SOA, 12)
  assert_eq(LITE_OP_CURATE_BATCHES_SOA, 13)

  let soa = encode_soa([
    @model.LiteRecord::new(id="1", position_ms=1000U, text="動畫彈幕"),
    @model.LiteRecord::new(id="2", position_ms=2500U, text="动画弹幕"),
  ])
  match
    handle_lite_op(
      10,
      pack_frame("heatmap", "", ascii("granularity_ms=1000\n"), soa),
    ) {
    Ok(out) => {
      let json = @model.decode_utf8_lossy(out, 0, out.length())
      assert_true(json.contains("\"granularity_ms\":1000"))
      assert_true(
        json.contains(
          "\"points\":[{\"time_ms\":0,\"count\":0},{\"time_ms\":1000,\"count\":1},{\"time_ms\":2000,\"count\":1}]",
        ),
      )
    }
    Err(e) => fail(e)
  }
  assert_true(handle_lite_op(10, pack_frame("unknown", "", b"", soa)) is Err(_))

  match
    handle_lite_op(
      11,
      pack_frame("", "", ascii("script_convert=simplified\n"), soa),
    ) {
    Ok(out) => {
      let rs = decode_soa(out)
      assert_eq(rs.length(), 2)
      assert_eq(rs[0].text, "动画弹幕")
      assert_eq(rs[1].text, "动画弹幕")
    }
    Err(e) => fail(e)
  }
  assert_eq(convert_script_text("動畫彈幕", "simplified", ""), "动画弹幕")
  assert_eq(convert_script_text("hello", "traditional", "hello=>你好"), "你好")

  let b0 = [@model.LiteRecord::new(id="a", position_ms=1000U, text="hello")]
  let b1 = [@model.LiteRecord::new(id="b", position_ms=6000U, text="hello")]
  let packed = pack_soa_batches([b0, b1])
  match unpack_soa_batches(packed) {
    Ok(bs) => {
      assert_eq(bs.length(), 2)
      assert_eq(bs[0].length(), 1)
      assert_eq(bs[1][0].position_ms, 6000U)
    }
    Err(e) => fail(e)
  }
  match
    handle_lite_op(
      12,
      pack_frame("", "", ascii("reference_index=0\n"), packed),
    ) {
    Ok(out) => {
      let packed_len = read_u32_le(out, 0)
      let batches = unpack_soa_batches(out[4:4 + packed_len].to_owned()).unwrap()
      assert_eq(batches.length(), 2)
      assert_eq(batches[1][0].position_ms, 1000U)
      let estimates = @model.decode_utf8_lossy(out, 4 + packed_len, out.length())
      assert_true(estimates.contains("\"batch_index\":1"))
      assert_true(estimates.contains("\"applied\":true"))
    }
    Err(e) => fail(e)
  }
  match
    handle_lite_op(
      13,
      pack_frame("500", "1", ascii("reference_index=0\n"), packed),
    ) {
    Ok(out) => {
      let packed_len = read_u32_le(out, 0)
      let batches = unpack_soa_batches(out[4:4 + packed_len].to_owned()).unwrap()
      assert_eq(batches[1][0].position_ms, 1000U)
      let report = @model.decode_utf8_lossy(out, 4 + packed_len, out.length())
      assert_true(report.contains("\"input_record_count\":2"))
      assert_true(report.contains("\"matched_group_count\":1"))
      assert_true(report.contains("\"confidence\":0.6"))
    }
    Err(e) => fail(e)
  }
  match
    handle_lite_op(
      13,
      pack_frame("500", "0", ascii("reference_index=0\n"), packed),
    ) {
    Ok(out) => {
      let packed_len = read_u32_le(out, 0)
      let batches = unpack_soa_batches(out[4:4 + packed_len].to_owned()).unwrap()
      assert_eq(batches[1][0].position_ms, 6000U)
      let report = @model.decode_utf8_lossy(out, 4 + packed_len, out.length())
      assert_true(report.contains("\"matched_group_count\":0"))
    }
    Err(e) => fail(e)
  }
}
