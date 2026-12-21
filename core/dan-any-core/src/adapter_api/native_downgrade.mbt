// 高级弹幕降级契约：平台适配器各自解释本平台的 native 载荷，产出可展示的文字块。
// 跨模块组件 ABI 统一走按平台批量调用（NativeDowngradeBatchRequest -> Response），
// 消除逐记录跨边界往返开销。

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

///| 单条平台降级函数：解释不出可展示文字时返回 None。
pub type NativeDowngradeFn = (NativeDowngradeInput) -> NativeDowngradeResult?

///| 批量平台降级函数：一次输入同平台多条记录，按序返回每条结果。
pub type NativeDowngradeBatchFn = (Array[NativeDowngradeInput]) -> Array[NativeDowngradeResult?]

///| 编码批量降级请求。
pub fn encode_native_downgrade_batch_request(
  inputs : Array[NativeDowngradeInput],
) -> Bytes {
  let items : Array[@v3.NativeDowngradeItem] = Array(capacity=inputs.length())
  for inp in inputs {
    items.push({ payload: inp.payload, extensions: inp.extensions })
  }
  let msg : @v3.NativeDowngradeBatchRequest = { items, }
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///| 解码批量降级请求；解码失败返回空数组。
pub fn decode_native_downgrade_batch_request(
  bytes : Bytes,
) -> Array[NativeDowngradeInput] {
  if bytes.length() == 0 {
    return []
  }
  let r : Result[@v3.NativeDowngradeBatchRequest, Error] = try {
    Ok(@v3.NativeDowngradeBatchRequest::read(@lib.BytesReader::from_bytes(bytes)))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(msg) => {
      let out : Array[NativeDowngradeInput] = Array(capacity=msg.items.length())
      for item in msg.items {
        out.push({ payload: item.payload, extensions: item.extensions })
      }
      out
    }
    Err(_) => []
  }
}

///| 编码批量降级响应。
pub fn encode_native_downgrade_batch_response(
  results : Array[NativeDowngradeResult?],
) -> Bytes {
  let out : Array[@v3.NativeDowngradeItemResult] = Array(capacity=results.length())
  for res in results {
    match res {
      Some(v) => {
        let blocks : Array[@v3.NativeDowngradeBlockMsg] = Array(capacity=v.blocks.length())
        for b in v.blocks {
          blocks.push({
            text: b.text,
            size_px: b.size_px,
            color_argb: b.color_argb,
            opacity: b.opacity,
            bold: b.bold,
          })
        }
        out.push({ parsed: true, blocks })
      }
      None => out.push({ parsed: false, blocks: [] })
    }
  }
  let msg : @v3.NativeDowngradeBatchResponse = { results: out }
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///| 解码批量降级响应；解码失败返回空数组。
pub fn decode_native_downgrade_batch_response(
  bytes : Bytes,
) -> Array[NativeDowngradeResult?] {
  if bytes.length() == 0 {
    return []
  }
  let r : Result[@v3.NativeDowngradeBatchResponse, Error] = try {
    Ok(@v3.NativeDowngradeBatchResponse::read(@lib.BytesReader::from_bytes(bytes)))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(msg) => {
      let out : Array[NativeDowngradeResult?] = Array(capacity=msg.results.length())
      for item in msg.results {
        if !item.parsed || item.blocks.length() == 0 {
          out.push(None)
        } else {
          let blocks : Array[NativeDowngradeBlock] = Array(capacity=item.blocks.length())
          for b in item.blocks {
            blocks.push({
              text: b.text,
              size_px: b.size_px,
              color_argb: b.color_argb,
              opacity: b.opacity,
              bold: b.bold,
            })
          }
          out.push(Some({ blocks, }))
        }
      }
      out
    }
    Err(_) => []
  }
}

///| 把跨模块批量二进制回调 `(Bytes) -> Bytes` 包装为 `NativeDowngradeBatchFn`。
pub fn wrap_downgrade_batch_bytes_fn(
  handler : (Bytes) -> Bytes,
) -> NativeDowngradeBatchFn {
  fn(inputs : Array[NativeDowngradeInput]) -> Array[NativeDowngradeResult?] {
    if inputs.length() == 0 {
      return []
    }
    let req_bytes = encode_native_downgrade_batch_request(inputs)
    let res = decode_native_downgrade_batch_response(handler(req_bytes))
    if res.length() == inputs.length() {
      res
    } else {
      Array::make(inputs.length(), None)
    }
  }
}

///| 把单条降级函数包装为批量降级函数。
pub fn lift_single_downgrade(f : NativeDowngradeFn) -> NativeDowngradeBatchFn {
  fn(inputs : Array[NativeDowngradeInput]) -> Array[NativeDowngradeResult?] {
    let out : Array[NativeDowngradeResult?] = Array(capacity=inputs.length())
    for inp in inputs {
      out.push(f(inp))
    }
    out
  }
}

///| 用跨模块批量二进制请求调用单条平台降级函数。
pub fn call_downgrade_batch_bytes(f : NativeDowngradeFn, bytes : Bytes) -> Bytes {
  let inputs = decode_native_downgrade_batch_request(bytes)
  if inputs.length() == 0 {
    return Bytes::make(0, b'\x00')
  }
  let out : Array[NativeDowngradeResult?] = Array(capacity=inputs.length())
  for inp in inputs {
    out.push(f(inp))
  }
  encode_native_downgrade_batch_response(out)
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

///| 读取来源扩展对象里的整数字段；缺失或非整数返回 None。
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
