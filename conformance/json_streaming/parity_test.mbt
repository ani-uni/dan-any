// 平台 JSON 载体的分块矩阵 parity：streaming vs Whole 兜底（逐字节）。
// 每个适配器使用其公开 testdata 样本；artplayer/baha/bili-json-up/vod 用测试文件里的字面量。


fn decode_batch(bytes : Bytes) -> @v3.ImportBatch {
  let r : Result[@v3.ImportBatch, Error] = try Ok(
    @v3.ImportBatch::read(@lib.BytesReader::from_bytes(bytes)),
  ) catch {
    e => Err(e)
  }
  r.unwrap()
}

fn first_diff(a : Bytes, b : Bytes) -> String {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  let mut i = 0
  while i < n && a[i] == b[i] {
    i += 1
  }
  "byte \{i} (len \{a.length()}/\{b.length()})"
}

fn parity_bytes(s : String) -> Bytes {
  @utf8.encode(s)
}

fn run_parity(
  adapter : &@adapter_api.DanmakuAdapter,
  streaming : @import_contract.StreamingAdapter,
  data : Bytes,
) -> Unit {
  let id = adapter.info().id
  @progress.clear_run()
  let ref_reg = @adapter_api.Registry::new()
  ref_reg.register(adapter)
  let ref_opts : @import_session.ImportOptions = {
    ..@import_session.ImportOptions::new(id),
    total_bytes: data.length().to_int64(),
    created_at_ms: 0L,
  }
  let whole = @import_session.ImportSession::new(ref_opts, None)
  whole.push(data)
  whole.finish(ref_reg)
  match whole.peek_error() {
    Some(e) => abort("Whole 导入失败 \{id}: \{e}")
    None => ()
  }
  let reference = whole.pull(0)
  for size in [1, 2, 3, 7, 64, 1024] {
    @progress.clear_run()
    let reg = @adapter_api.Registry::new()
    reg.register(adapter)
    reg.register_streaming(id, streaming)
    let opts : @import_session.ImportOptions = {
      ..@import_session.ImportOptions::new(id),
      total_bytes: data.length().to_int64(),
      created_at_ms: 0L,
    }
    let s = @import_session.ImportSession::new(opts, reg.streaming(id))
    let mut off = 0
    while off < data.length() {
      let end = if off + size < data.length() {
        off + size
      } else {
        data.length()
      }
      s.push(Bytes::from_iter(data[off:end].to_array().iter()))
      off = end
    }
    s.finish(reg)
    match s.peek_error() {
      Some(e) => abort("流式导入失败 \{id} size=\{size}: \{e}")
      None => ()
    }
    let out = s.pull(0)
    if !(out == reference) {
      let wb = decode_batch(reference)
      let sb = decode_batch(out)
      abort(
        "parity 失败 \{id} size=\{size} | whole rec=\{wb.records.length()} org=\{wb.origins.length()} | stream rec=\{sb.records.length()} org=\{sb.origins.length()} | \{first_diff(reference, out)}",
      )
    }
  }
}

test "aiyifan JSON parity" {
  run_parity(
    @aiyifan.AiyifanJsonAdapter::new(),
    @aiyifan.AiyifanJsonAdapter::new().streaming(),
    parity_bytes(@aiyifan.aiyifan_web_sample()),
  )
}

test "animeko JSON parity" {
  run_parity(
    @animeko.AnimekoJsonAdapter::new(),
    @animeko.AnimekoJsonAdapter::new().streaming(),
    parity_bytes(@animeko.animeko_response_sample()),
  )
}

test "artplayer JSON parity" {
  let text = "{\"danuni\":{\"meassage\":\"Converted by DanUni!\",\"version\":\"JS/TS dan-any (v2.4.0)\",\"data\":\"pid-9\"},\"danmuku\":[{\"text\":\"包装弹幕\",\"time\":1.5,\"mode\":0,\"color\":\"#FFFFFF\",\"border\":false,\"style\":{}}]}"
  run_parity(
    @artplayer.ArtplayerJsonAdapter::new(),
    @artplayer.ArtplayerJsonAdapter::new().streaming(),
    parity_bytes(text),
  )
}

test "baha JSON parity" {
  let text = "{\"data\":{\"totalCount\":1,\"danmu\":[{\"sn\":1001,\"text\":\"弹幕一\",\"time\":123,\"color\":\"#FFFFFF\",\"size\":1,\"position\":0,\"userid\":\"alice\"}]}}"
  run_parity(
    @baha.BahaJsonAdapter::new(),
    @baha.BahaJsonAdapter::new().streaming(),
    parity_bytes(text),
  )
}

test "bili-json-up parity" {
  let item = "{\"id\":123,\"id_str\":\"123\",\"type\":1,\"aid\":810872,\"bvid\":\"BV1Qx411N7Yc\",\"oid\":1176840,\"mid\":456,\"mid_hash\":\"aabbccdd\",\"pool\":1,\"attrs\":\"1,21\",\"progress\":65000,\"mode\":1,\"msg\":\"up 看到的弹幕\",\"state\":0,\"fontsize\":25,\"color\":\"ff7204\",\"ctime\":1672574400,\"uname\":\"某UP\",\"uface\":\"\",\"title\":\"t\",\"self_seen\":false,\"like_count\":5,\"user_like\":1,\"p_title\":\"\",\"cover\":\"\",\"is_charge\":false,\"is_charge_plus\":false,\"following\":false,\"extra_cps\":null}"
  let text = "{\"code\":0,\"message\":\"0\",\"ttl\":1,\"data\":{\"page\":{},\"result\":[" + item + "]}}"
  run_parity(
    @biliup.BiliJsonUpAdapter::new(),
    @biliup.BiliJsonUpAdapter::new().streaming(),
    parity_bytes(text),
  )
}

test "hanjutv JSON parity" {
  run_parity(
    @hanjutv.HanjutvJsonAdapter::new(),
    @hanjutv.HanjutvJsonAdapter::new().streaming(),
    parity_bytes(@hanjutv.real_envelope),
  )
}

test "hongguo JSON parity" {
  run_parity(
    @hongguo.HongguoJsonAdapter::new(),
    @hongguo.HongguoJsonAdapter::new().streaming(),
    parity_bytes(@hongguo.real_web_response),
  )
}

test "leshi JSON parity" {
  run_parity(
    @leshi.LeshiJsonAdapter::new(),
    @leshi.LeshiJsonAdapter::new().streaming(),
    parity_bytes(@leshi.real_segment),
  )
}

test "maiduidui JSON parity" {
  run_parity(
    @maiduidui.MaiduiduiJsonAdapter::new(),
    @maiduidui.MaiduiduiJsonAdapter::new().streaming(),
    parity_bytes(@maiduidui.minimal_item),
  )
}

test "mgtv JSON parity" {
  run_parity(
    @mgtv.MgtvJsonAdapter::new(),
    @mgtv.MgtvJsonAdapter::new().streaming(),
    parity_bytes(@mgtv.mgtv_cdn_sample()),
  )
}

test "migu JSON parity" {
  run_parity(
    @migu.MiguJsonAdapter::new(),
    @migu.MiguJsonAdapter::new().streaming(),
    parity_bytes(@migu.real_envelope),
  )
}

test "renren JSON parity" {
  run_parity(
    @renren.RenrenJsonAdapter::new(),
    @renren.RenrenJsonAdapter::new().streaming(),
    parity_bytes(@renren.real_static),
  )
}

test "sohu JSON parity" {
  run_parity(
    @sohu.SohuJsonAdapter::new(),
    @sohu.SohuJsonAdapter::new().streaming(),
    parity_bytes(@sohu.real_response),
  )
}

test "tencent JSON parity" {
  run_parity(
    @tencent.TencentJsonAdapter::new(),
    @tencent.TencentJsonAdapter::new().streaming(),
    parity_bytes(@tencent.sample_12()),
  )
}

test "vod JSON parity" {
  let text = "{\"code\":23,\"name\":\"庆余年 第1集\",\"danum\":3,\"danmuku\":[[2,\"right\",\"#fff\",\"\",\"欢迎\",\"1.1.1.1\",\"12-01 10:00\",\"27.5px\",\"system\"],[6,\"top\",\"#fb7299\",\"\",\"礼仪\",\"1.1.1.1\",\"12-01 10:00\",\"27.5px\",\"system\"],[12.34,\"right\",\"rgb(0, 255, 170)\",\"cid-1\",\"滚动\",\"1.2.3.4\",\"12-01 10:01\",\"27.5px\",\"游客\"]]}"
  run_parity(
    @vod.VodJsonAdapter::new(),
    @vod.VodJsonAdapter::new().streaming(),
    parity_bytes(text),
  )
}

test "xigua JSON parity" {
  run_parity(
    @xigua.XiguaJsonAdapter::new(),
    @xigua.XiguaJsonAdapter::new().streaming(),
    parity_bytes(@xigua.real_segment),
  )
}

test "youku CDN JSON parity" {
  run_parity(
    @youku.YoukuJsonAdapter::new(),
    @youku.YoukuJsonAdapter::new().streaming(),
    parity_bytes(@youku.youku_cdn_sample()),
  )
}

///|
test "压缩输入：gzip/zlib 分块流式与 Whole 逐字节一致" {
  let data = parity_bytes(@aiyifan.aiyifan_web_sample())
  let id = "dan_any.adapter.aiyifan-json"
  @progress.clear_run()
  let ref_reg = @adapter_api.Registry::new()
  ref_reg.register(@aiyifan.AiyifanJsonAdapter::new())
  let ref_opts : @import_session.ImportOptions = {
    ..@import_session.ImportOptions::new(id),
    total_bytes: data.length().to_int64(),
    created_at_ms: 0L,
  }
  let whole = @import_session.ImportSession::new(ref_opts, None)
  whole.push(data)
  whole.finish(ref_reg)
  let reference = whole.pull(0)
  for (label, compressed) in [
    ("gzip", @gzip.gzip(data)),
    ("zlib", @zlib.zlib(data)),
  ] {
    @progress.clear_run()
    let reg = @adapter_api.Registry::new()
    reg.register(@aiyifan.AiyifanJsonAdapter::new())
    reg.register_streaming(
      id,
      @aiyifan.AiyifanJsonAdapter::new().streaming(),
    )
    let opts : @import_session.ImportOptions = {
      ..@import_session.ImportOptions::new(id),
      total_bytes: compressed.length().to_int64(),
      created_at_ms: 0L,
    }
    let s = @import_session.ImportSession::new(opts, reg.streaming(id))
    let mut off = 0
    while off < compressed.length() {
      let end = if off + 7 < compressed.length() {
        off + 7
      } else {
        compressed.length()
      }
      s.push(Bytes::from_iter(compressed[off:end].to_array().iter()))
      off = end
    }
    s.finish(reg)
    match s.peek_error() {
      Some(e) => abort("压缩流式导入失败 \{label}: \{e}")
      None => ()
    }
    let out = s.pull(0)
    if !(out == reference) {
      abort("压缩流式 parity 失败 \{label}: \{first_diff(reference, out)}")
    }
  }
}
