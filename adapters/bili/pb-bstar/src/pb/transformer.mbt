// bili-pb-bstar 导出转换器——bili-pb 的 bstar 变体。
//
// 导出前把批次身份 bstar→bili（platform/format/adapter_id/扩展前缀/权重算法），
// 再完全委托 bili-pb 的三条路由（原生还原 / 跨格式 dan_any_ext / 有损 dan_any_lossy）。
// 本模块不包含任何 PB 解析或字段映射逻辑。

///|
#derive(Eq)
pub(all) enum BiliPbBstarEmbedMode {
  Embed
  Lossy
  Pure
}

///|
fn map_mode(m : BiliPbBstarEmbedMode) -> @bilisem.BiliEmbedMode {
  match m {
    BiliPbBstarEmbedMode::Embed => @bilisem.BiliEmbedMode::Embed
    BiliPbBstarEmbedMode::Lossy => @bilisem.BiliEmbedMode::Lossy
    BiliPbBstarEmbedMode::Pure => @bilisem.BiliEmbedMode::Pure
  }
}

///|
/// bstar PB 转换器（薄翻译层）
pub struct BiliPbBstarTransformer {
  inner : @bili_pb.BiliPbTransformer
}

///|
pub fn BiliPbBstarTransformer::new() -> Self {
  { inner: @bili_pb.BiliPbTransformer::new() }
}

///|
pub fn BiliPbBstarTransformer::with_options(
  skip_command : Bool,
  embed : BiliPbBstarEmbedMode,
) -> Self {
  { inner: @bili_pb.BiliPbTransformer::with_options(skip_command, map_mode(embed)) }
}

///|
pub impl @adapter_api.DanmakuTransformer for BiliPbBstarTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: BILI_PB_BSTAR_TRANSFORMER_ID, version: BILI_PB_BSTAR_VERSION, platform: "bili", carrier: "pb", format_version: None, source: Some("bstar"), }
}

///|
/// 导出：先把 origins 身份 bstar→bili（供 bili-pb 识别原生来源），再委托 bili-pb；
/// 最后把产物里的 dan_any_client 改写为 bstar transformer 身份（bili-pb 会写自己的 id）。
///|
/// 分片导出会话：委托 bili-pb 的会话，完成后重写产物客户端信息。
pub struct BiliPbBstarExportSession {
  inner : @bili_pb.BiliPbExportSession
}

///|
pub fn BiliPbBstarExportSession::new(
  t : BiliPbBstarTransformer,
  batch : @v3.DanmakuBundle,
) -> BiliPbBstarExportSession raise {
  { inner: @bili_pb.BiliPbExportSession::new(t.inner, map_batch_export(batch)) }
}

///|
pub fn BiliPbBstarExportSession::new_with_config(
  t : BiliPbBstarTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> BiliPbBstarExportSession raise {
  { inner: @bili_pb.BiliPbExportSession::new_with_config(t.inner, map_batch_export(batch), config) }
}

///|
pub fn BiliPbBstarExportSession::step(
  self : BiliPbBstarExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  match (self.inner).step(budget) {
    @adapter_api.ExportStep::Done(bytes) =>
      @adapter_api.ExportStep::Done(rewrite_client_info(bytes))
    @adapter_api.ExportStep::Running(processed, total) =>
      @adapter_api.ExportStep::Running(processed, total)
  }
}

pub impl @adapter_api.DanmakuTransformer for BiliPbBstarTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let bytes = @adapter_api.DanmakuTransformer::export_bytes(
    self.inner,
    map_batch_export(batch),
  )
  rewrite_client_info(bytes)
}

pub impl @adapter_api.DanmakuTransformer for BiliPbBstarTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let bytes = @adapter_api.DanmakuTransformer::export_bytes_with_config(
    self.inner,
    map_batch_export(batch),
    config,
  )
  rewrite_client_info(bytes)
}

///|
/// 从旧 dan_any_client JSON 里取 `data` 字段（迁移提示），失败/缺失返回 "{}"。
fn client_data_of(old : String) -> String {
  let r : Result[String, Error] = try {
    match @jsonlib.parse(old) {
      @jsonlib.Json::Object(m) =>
        match m.get("data") {
          Some(@jsonlib.Json::String(s)) => Ok(s)
          _ => Ok("{}")
        }
      _ => Ok("{}")
    }
  } catch {
    _ => Err(Failure("bad json"))
  }
  match r {
    Ok(s) => s
    Err(_) => "{}"
  }
}

///|
/// 把 bili-pb 写入的 dan_any_client 改写为 bstar transformer 身份，保留原 data 迁移提示。
/// 产物只含刚写出的已知字段，重新序列化安全。
fn rewrite_client_info(bytes : Bytes) -> Bytes raise {
  let reply = @bilidm.DmSegMobileReply::read(@lib.BytesReader::from_bytes(bytes))
  match reply.dan_any_client {
    Some(old) => {
      let data = client_data_of(old)
      let encoded : Result[String, Error] = Ok(
        @bilisem
        .client_info(BILI_PB_BSTAR_TRANSFORMER_ID, BILI_PB_BSTAR_VERSION, data)
        .to_json(),
      )
      match encoded {
        Ok(s) => {
          reply.dan_any_client = Some(s)
          let buf : @buffer.Buffer = Buffer()
          let wrote : Result[Unit, Error] = try {
            reply.write(buf)
            Ok(())
          } catch {
            _ => Err(Failure("write failed"))
          }
          match wrote {
            Ok(_) => buf.to_bytes()
            Err(_) => bytes
          }
        }
        Err(_) => bytes
      }
    }
    None => bytes
  }
}
