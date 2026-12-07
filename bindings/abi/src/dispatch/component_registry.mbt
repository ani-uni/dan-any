// 组件桥接的 adapter / transformer。
//
// 宿主注册的是 (Bytes) -> Bytes? 回调；这里把它们包装成 core 的 DanmakuAdapter /
// DanmakuTransformer trait 对象，让 core 的 parser / converter 在 MoonBit 内跑完整
// detect → import → convert → export 链路。主包与 converter 都不内置任何 adapter。

///| 组件回调表（与 dispatch 共享同一注册表）
///| (component_id, seed, input) -> 结果；seed 用于导入时的确定性 ID 生成。
type ComponentCaller = (String, UInt64, Bytes) -> Bytes?

///| detect 回调存在时可检测；否则一律不命中
pub struct ComponentAdapter {
  info : @adapter_api.AdapterInfo
  detect_component_id : String?
  import_component_id : String?
  caller : ComponentCaller
  ///| 导入用的确定性 ID 种子（非导入场景为 0）。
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
      match (self.caller)(id, 0UL, bytes) {
        Some(result) => result.length() > 0 && result[0] != b'\x00'
        None => false
      }
  }
}

pub impl @adapter_api.DanmakuAdapter for ComponentAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  _idp : &@identity.RecordIdProvider,
) -> @v3.ImportBatch raise {
  let id = match self.import_component_id {
    Some(id) => id
    None => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  match (self.caller)(id, self.seed, bytes) {
    None => raise @adapter_api.AdapterError::MalformedInput("组件未注册: \{id}")
    Some(result) =>
      try @v3.ImportBatch::read(@lib.BytesReader::from_bytes(result)) catch {
        _ => raise @adapter_api.AdapterError::MalformedInput("组件返回非法 ImportBatch: \{id}")
      }
  }
}

///| 组件持有的 transformer 元信息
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
  batch : @v3.ImportBatch,
) -> Bytes raise {
  let buf : @buffer.Buffer = Buffer()
  batch.write(buf)
  match (self.caller)(self.export_component_id, 0UL, buf.to_bytes()) {
    None => raise @adapter_api.AdapterError::MalformedInput("组件未注册: \{self.export_component_id}")
    Some(result) => result
  }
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
      // transformer id 由 adapter id 推导（dan_any.adapter.<slug> → dan_any.transformer.<slug>），
      // 与 converter.resolve_transformer 的约定一致。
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

impl @adapter_api.StreamParsable for ComponentAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}
