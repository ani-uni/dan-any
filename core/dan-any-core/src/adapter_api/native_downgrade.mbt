// 高级弹幕降级契约：平台适配器各自解释本平台的 native 载荷，产出可展示的文字块。
//
// 降级函数只解释载荷，不修改记录；把文字块投影回 Danmaku（body/placement/tags/digest）
// 由调用方统一完成，保证各平台降级产物的形态一致。

///| 降级函数的输入：native 载荷 + 该记录关联来源的平台扩展（原始 mode 等定位信息）。
#derive(Eq, Debug)
pub(all) struct NativeDowngradeInput {
  payload : Bytes
  extensions : Array[@v3.ExtensionPayload]
}

///| 降级产出的单个文字块。
#derive(Eq, Debug)
pub(all) struct NativeDowngradeBlock {
  text : String
  size_px : UInt? // 载荷内声明的字号；未声明为 None
  color_argb : UInt? // 载荷内声明的文字颜色 0xAARRGGBB；未声明为 None
  opacity : UInt? // 载荷内声明的不透明度百分比 0-100；未声明为 None
  bold : Bool? // 载荷内声明的加粗；未声明为 None
}

///| 一次降级解释的结果：按展示顺序排列的文字块（至少一个）。
#derive(Eq, Debug)
pub(all) struct NativeDowngradeResult {
  blocks : Array[NativeDowngradeBlock]
}

///| 平台降级函数：解释不出可展示文字时返回 None。
pub type NativeDowngradeFn = (NativeDowngradeInput) -> NativeDowngradeResult?

///| 编码跨模块降级调用请求。
pub fn encode_native_downgrade_call_request(
  input : NativeDowngradeInput,
) -> Bytes {
  let msg : @v3.NativeDowngradeCallRequest = {
    payload: input.payload,
    extensions: input.extensions,
  }
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///| 解码跨模块降级调用请求；解码失败返回 None。
pub fn decode_native_downgrade_call_request(
  bytes : Bytes,
) -> NativeDowngradeInput? {
  let r : Result[@v3.NativeDowngradeCallRequest, Error] = try {
    Ok(@v3.NativeDowngradeCallRequest::read(@lib.BytesReader::from_bytes(bytes)))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(msg) => Some({ payload: msg.payload, extensions: msg.extensions })
    Err(_) => None
  }
}

///| 编码跨模块降级调用响应。
pub fn encode_native_downgrade_call_response(
  res : NativeDowngradeResult?,
) -> Bytes {
  let msg : @v3.NativeDowngradeCallResponse = match res {
    Some(v) => {
      let blocks : Array[@v3.NativeDowngradeBlockMsg] = []
      for b in v.blocks {
        blocks.push({
          text: b.text,
          size_px: b.size_px,
          color_argb: b.color_argb,
          opacity: b.opacity,
          bold: b.bold,
        })
      }
      { parsed: true, blocks }
    }
    None => { parsed: false, blocks: [] }
  }
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///| 解码跨模块降级调用响应；未解析或解码失败返回 None。
pub fn decode_native_downgrade_call_response(
  bytes : Bytes,
) -> NativeDowngradeResult? {
  if bytes.length() == 0 {
    return None
  }
  let r : Result[@v3.NativeDowngradeCallResponse, Error] = try {
    Ok(@v3.NativeDowngradeCallResponse::read(@lib.BytesReader::from_bytes(bytes)))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(msg) => {
      if !msg.parsed || msg.blocks.length() == 0 {
        return None
      }
      let blocks : Array[NativeDowngradeBlock] = []
      for b in msg.blocks {
        blocks.push({
          text: b.text,
          size_px: b.size_px,
          color_argb: b.color_argb,
          opacity: b.opacity,
          bold: b.bold,
        })
      }
      Some({ blocks, })
    }
    Err(_) => None
  }
}

///| 把跨模块二进制降级回调 `(Bytes) -> Bytes` 包装为 `NativeDowngradeFn`。
pub fn wrap_downgrade_bytes_fn(handler : (Bytes) -> Bytes) -> NativeDowngradeFn {
  fn(input : NativeDowngradeInput) -> NativeDowngradeResult? {
    let req_bytes = encode_native_downgrade_call_request(input)
    decode_native_downgrade_call_response(handler(req_bytes))
  }
}

///| 用跨模块二进制请求调用平台降级函数。
pub fn call_downgrade_bytes(f : NativeDowngradeFn, bytes : Bytes) -> Bytes {
  match decode_native_downgrade_call_request(bytes) {
    Some(input) => encode_native_downgrade_call_response(f(input))
    None => Bytes::make(0, b'\x00')
  }
}

///| 读取来源扩展的 JSON 对象载荷；非 JSON 或类型不符返回 None。
pub fn native_downgrade_ext_object(
  input : NativeDowngradeInput,
  payload_type : String,
) -> @json.Json? {
  for e in input.extensions {
    if e.payload_type != payload_type {
      continue
    }
    let text : String = try @utf8.decode(e.data.clamped_view()) catch { _ => continue }
    let parsed : @json.Json = try @json.parse(text) catch { _ => continue }
    return Some(parsed)
  }
  None
}

///| 读取来源扩展对象里的整数字段（JSON number 或数值串）；缺失或非数值返回 None。
pub fn native_downgrade_ext_int(
  input : NativeDowngradeInput,
  payload_type : String,
  key : String,
) -> Int? {
  let obj = match native_downgrade_ext_object(input, payload_type) {
    Some(v) => v
    None => return None
  }
  match obj {
    @json.Json::Object(m) =>
      match m.get(key) {
        Some(@json.Json::Number(n, ..)) =>
          if n == n.to_int().to_double() {
            Some(n.to_int())
          } else {
            None
          }
        _ => None
      }
    _ => None
  }
}

///| 按 platform 查找已注册的降级函数。
pub fn Registry::get_native_downgrade(
  self : Registry,
  platform : String,
) -> NativeDowngradeFn? {
  self.native_downgrades.get(platform)
}

///| 注册平台降级函数（同 platform 后注册覆盖先注册）。
pub fn Registry::register_native_downgrade(
  self : Registry,
  platform : String,
  f : NativeDowngradeFn,
) -> Unit {
  self.native_downgrades[platform] = f
}

///| 当前已注册降级函数的平台列表（注册序）。
pub fn Registry::list_native_downgrades(self : Registry) -> Array[String] {
  self.native_downgrades.keys().collect()
}
