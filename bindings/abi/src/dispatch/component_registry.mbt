// 组件桥接的 adapter / transformer：把宿主注册的组件回调包装成 core 的
// DanmakuAdapter / DanmakuTransformer，让 core 在 MoonBit 内跑完整链路。
// 回调签名 (id, seed, input) -> output：payload 直接传递，不做任何二进制分帧。

///| 组件回调：(component_id, seed, input, config) -> 结果；seed 用于确定性 ID 生成。
pub type ComponentCaller = (String, UInt64, Bytes, Bytes) -> Bytes?

///| 组件回调表（与 dispatch 共享同一注册表）。
let component_registry : Ref[Map[String, (Bytes, UInt64, Bytes) -> Bytes?]] = Ref(Map([]))

///| 注册组件调用器：id → (payload, seed, config) → 结果字节。payload 与 config 直接透传，无分帧。
pub fn register_component(
  id : String,
  handler : (Bytes, UInt64, Bytes) -> Bytes?,
) -> Unit {
  component_registry.val[id] = handler
}

///| 直接调用已注册组件；未注册返回 None。payload、seed 与 config 原样传给回调。
pub fn call_component(
  id : String,
  payload : Bytes,
  seed : UInt64,
  config~ : Bytes = Bytes::make(0, b'\x00'),
) -> Bytes? {
  match component_registry.val.get(id) {
    Some(handler) => handler(payload, seed, config)
    None => None
  }
}

///| 供组件桥接 Registry 使用的调用器：把 seed、input 与 config 原样传给组件。
pub fn component_caller(
  id : String,
  seed : UInt64,
  input : Bytes,
  config : Bytes,
) -> Bytes? {
  call_component(id, input, seed, config~)
}

///| detect 回调存在时可检测；否则一律不命中。
pub struct ComponentAdapter {
  info : @adapter_api.AdapterInfo
  detect_component_id : String?
  import_component_id : String?
  caller : ComponentCaller
  seed : UInt64
}

pub impl @adapter_api.DanmakuAdapter for ComponentAdapter with fn info(self) -> @adapter_api.AdapterInfo {
  self.info
}

pub impl @adapter_api.DanmakuAdapter for ComponentAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  match self.detect_component_id {
    None => false
    Some(id) =>
      match (self.caller)(id, 0UL, bytes, Bytes::make(0, b'\x00')) {
        Some(result) => result.length() > 0 && result[0] != b'\x00'
        None => false
      }
  }
}

pub impl @adapter_api.DanmakuAdapter for ComponentAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  @adapter_api.DanmakuAdapter::import_bytes_with_config(
    self,
    bytes,
    idp,
    Bytes::make(0, b'\x00'),
  )
}

pub impl @adapter_api.DanmakuAdapter for ComponentAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  _idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let id = match self.import_component_id {
    Some(id) => id
    None => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  match (self.caller)(id, self.seed, bytes, config) {
    None => raise @adapter_api.AdapterError::MalformedInput("组件未注册: \{id}")
    Some(result) => {
      if result.length() >= 4 &&
        result[0] == b'\xFF' &&
        result[1] == b'\x00' &&
        result[2] == b'\xFF' &&
        result[3] == b'\x00' {
        let msg = @utf8.decode_lossy(result[4:])
        if msg.contains("LossyReimportRejected") || msg.contains("lossy") || msg.contains("有损") {
          raise @adapter_api.AdapterError::LossyReimportRejected(msg)
        }
        raise @adapter_api.AdapterError::MalformedInput(msg)
      }
      try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(result)) catch {
        _ => raise @adapter_api.AdapterError::MalformedInput("组件返回非法 DanmakuBundle: \{id}")
      }
    }
  }
}

///| 组件持有的 transformer 元信息。
pub struct ComponentTransformer {
  info : @adapter_api.AdapterInfo
  export_component_id : String
  caller : ComponentCaller
}

pub impl @adapter_api.DanmakuTransformer for ComponentTransformer with fn info(self) -> @adapter_api.AdapterInfo {
  self.info
}

pub impl @adapter_api.DanmakuTransformer for ComponentTransformer with fn export_bytes(
  self,
  bundle : @v3.DanmakuBundle,
) -> Bytes raise {
  @adapter_api.DanmakuTransformer::export_bytes_with_config(
    self,
    bundle,
    Bytes::make(0, b'\x00'),
  )
}

pub impl @adapter_api.DanmakuTransformer for ComponentTransformer with fn export_bytes_with_config(
  self,
  bundle : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  bundle.write(buf)
  match (self.caller)(self.export_component_id, 0UL, buf.to_bytes(), config) {
    None => raise @adapter_api.AdapterError::MalformedInput("组件未注册: \{self.export_component_id}")
    Some(result) => result
  }
}

impl @adapter_api.StreamParsable for ComponentAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///| 从宿主注入的描述构造 Registry。
///| can_* 与 component_id 双重门槛：未声明能力的字段不注册，避免误调用。
pub fn registry_from_registrations(
  registrations : Array[@abiv1.AdapterRegistration],
  caller : ComponentCaller,
  seed : UInt64,
) -> @adapter_api.Registry {
  let registry = @adapter_api.Registry::new()
  for reg in registrations {
    if reg.id == "" {
      continue
    }
    let info : @adapter_api.AdapterInfo = {
      id: reg.id,
      version: reg.version,
      platform: reg.platform,
      carrier: reg.carrier,
      format_version: reg.format_version,
      source: reg.source,
    }
    let detect_id = if reg.can_detect && reg.detect_component_id != "" {
      Some(reg.detect_component_id)
    } else {
      None
    }
    let import_id = if reg.can_import && reg.component_id != "" {
      Some(reg.component_id)
    } else {
      None
    }
    if detect_id != None || import_id != None {
      let adapter = ComponentAdapter::{
        info,
        detect_component_id: detect_id,
        import_component_id: import_id,
        caller,
        seed,
      }
      registry.register(adapter)
    }
    if reg.can_export && reg.export_component_id != "" {
      // transformer id 由 adapter id 推导，与 converter.resolve_transformer 一致。
      let transformer_id = if reg.id.has_prefix("dan_any.adapter.") {
        "dan_any.transformer." + reg.id[16:].to_owned()
      } else {
        "dan_any.transformer." + reg.id
      }
      let transformer_info : @adapter_api.AdapterInfo = { ..info, id: transformer_id }
      let transformer = ComponentTransformer::{
        info: transformer_info,
        export_component_id: reg.export_component_id,
        caller,
      }
      registry.register_transformer(transformer)
    }
  }
  registry
}

///| 显式注册优先；否则从全局组件表自动推断（全部可导入/可检测）。
pub fn registry_for_seed(seed : UInt64) -> @adapter_api.Registry {
  let auto : Array[@abiv1.AdapterRegistration] = []
  for id, _ in component_registry.val {
    auto.push({
      ..@abiv1.AdapterRegistration::default(),
      id,
      component_id: id,
      can_import: true,
      can_detect: true,
      detect_component_id: id,
    })
  }
  registry_from_registrations(auto, component_caller, seed)
}
