// dan-any JS 绑定（ABI v1）。ESM，Bytes ↔ Uint8Array 由 MoonBit JS 后端直接映射。
// 两类入口：
//   ① 底层：dan_any_js_process(Request二进制) → Response二进制（宿主自组 protobuf）
//   ② 语义：dan_any_detect/import/call_component —— 宿主传原始字节与提示，
//          内部构造 Request，返回 Response 二进制（宿主用 generated TS 解码）。

///| ABI 版本
#export_name("dan_any_js_abi_version")
pub fn dan_any_js_abi_version() -> Int32 {
  @abi.ABI_VERSION
}

///| 内置 streaming 能力（P1b）：bili XML 单遍解析随主包提供，宿主注册子路径组件后即可用。
let builtin_streaming_ready : Ref[Bool] = Ref(false)

fn ensure_builtin_streaming() -> Unit {
  if builtin_streaming_ready.val {
    return
  }
  builtin_streaming_ready.val = true
  @abi.register_streaming(
    "dan_any.adapter.bili-xml",
    @builtin_bili_xml.BiliXmlAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.xigua-json",
    @builtin_xigua_json.XiguaJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.vod-json",
    @builtin_vod_json.VodJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.tencent-json",
    @builtin_tencent_json.TencentJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.sohu-json",
    @builtin_sohu_json.SohuJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.renren-json",
    @builtin_renren_json.RenrenJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.migu-json",
    @builtin_migu_json.MiguJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.mgtv-json",
    @builtin_mgtv_json.MgtvJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.maiduidui-json",
    @builtin_maiduidui_json.MaiduiduiJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.leshi-json",
    @builtin_leshi_json.LeshiJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.hongguo-json",
    @builtin_hongguo_json.HongguoJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.hanjutv-json",
    @builtin_hanjutv_json.HanjutvJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.bili-json-up",
    @builtin_bili_json-up.BiliJsonUpAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.baha-json",
    @builtin_baha_json.BahaJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.artplayer-json",
    @builtin_artplayer_json.ArtplayerJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.animeko-json",
    @builtin_animeko_json.AnimekoJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.aiyifan-json",
    @builtin_aiyifan_json.AiyifanJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.danuni-v2-json",
    @builtin_danuni_v2_json.DanuniV2JsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.ddplay-json",
    @builtin_ddplay_json.DdplayJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.dplayer-json",
    @builtin_dplayer_json.DplayerJsonAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.generic-ass",
    @builtin_ass.AssAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.bili-pb",
    @builtin_bili_pb.BiliPbAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.bili-pb-bstar",
    @builtin_bili_pb_bstar.BiliPbBstarAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.bili-pb-command",
    @builtin_bili_pb_command.BiliPbCommandAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.iqiyi-pb",
    @builtin_iqiyi_pb.IqiyiPbAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.tencent-pb",
    @builtin_tencent_pb.TencentPbAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.danuni-v2-pb",
    @builtin_danuni_v2_pb.DanuniV2PbAdapter::new().streaming(),
  )
  @abi.register_streaming(
    "dan_any.adapter.xigua-pb",
    @builtin_xigua_pb.XiguaPbAdapter::new().streaming(),
  )
}

///| 底层 Request → Response
#export_name("dan_any_js_process")
pub fn dan_any_js_process(request : Bytes) -> Bytes {
  ensure_builtin_streaming()
  @abi.handle_request(request)
}

///| 构造 Request 并编码
fn encode_request(req : @abiv1.Request) -> Bytes {
  let r : Result[Bytes, Error] = try Ok(encode_request_raise(req)) catch { e => Err(e) }
  match r {
    Ok(b) => b
    Err(_) => Bytes::make(0, b'\x00')
  }
}

fn encode_request_raise(req : @abiv1.Request) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  req.write(buf)
  buf.to_bytes()
}

///| 语义 detect：已移除独立 OP_DETECT；detect 能力由调用方用 OP_IMPORT_OPEN（FRAMES）指定 adapter 完成。
///| 兼容保留导出，返回空 DetectResult 编码（无候选）。
#export_name("dan_any_detect")
pub fn dan_any_detect(
  input : Bytes,
  platform_hint : String?,
  codec_hint : @parserproto.Codec?,
) -> Bytes {
  ignore(input)
  ignore(platform_hint)
  ignore(codec_hint)
  // 返回空 DetectResult 的 Response（detected 字段为空，表示无候选）。
  let resp : @abiv1.Response = { ..@abiv1.Response::default() }
  let r : Result[Bytes, Error] = try {
    let buf : Buffer = Buffer()
    resp.write(buf)
    Ok(buf.to_bytes())
  } catch {
    e => Err(e)
  }
  match r {
    Ok(b) => b
    Err(_) => Bytes::make(0, b'\x00')
  }
}

///| 语义 import：输入原始字节 + adapter_id → 帧流（经会话式 ABI）。
#export_name("dan_any_import")
pub fn dan_any_import(
  input : Bytes,
  adapter_id : String,
  codec_hint : @parserproto.Codec?,
) -> Bytes {
  ignore(codec_hint)
  let resp = @abi.process_stream_once(input, adapter_id, [])
  match resp.exported_bytes {
    Some(b) => b
    None => Bytes::make(0, b'\x00')
  }
}

///| 语义组件调用：component_id + payload → 组件返回字节
#export_name("dan_any_call_component")
pub fn dan_any_call_component(component_id : String, payload : Bytes) -> Bytes {
  let req : @abiv1.Request = {
    ..@abiv1.Request::default(),
    op: @abiv1.OP_COMPONENT_CALL,
    batch: Bytes::make(0, b'\x00'),
    created_at_ms: None,
    input_bytes: Bytes::make(0, b'\x00'),
    detect_options: None,
    adapter_id: None,
    component_id: Some(component_id),
    component_payload: payload,
    input_selection: None,
    output_adapter_id: None,
    adapter_registrations: [],
  }
  @abi.handle_request(encode_request(req))
}

///| 注册组件调用器（宿主注入）：id → (payload) → 结果字节
#export_name("dan_any_register_component")
pub fn dan_any_register_component(id : String, handler : (Bytes) -> Bytes?) -> Unit {
  @abi.register_component(id, handler)
}
