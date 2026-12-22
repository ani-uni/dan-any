// RunPipeline：插件步骤链。注册的插件走内存快路径，其余经组件桥接回退。

///| 内存管线插件回调：(bundle, method, config, created_at_ms) → Ok((output_bundle, report)) | Err(msg)。
pub type PipelinePluginHandler = (
  @v3.DanmakuBundle,
  String,
  Bytes,
  UInt64,
) -> Result[(@v3.DanmakuBundle, Bytes), String]

let pipeline_plugin_registry : Ref[Map[String, PipelinePluginHandler]] = Ref(Map([]))

///| 注册管线插件（同 id 覆盖）。
pub fn register_pipeline_plugin(
  plugin_id : String,
  handler : PipelinePluginHandler,
) -> Unit {
  pipeline_plugin_registry.val[plugin_id] = handler
}

///| 清空已注册的管线插件。
pub fn clear_pipeline_plugins() -> Unit {
  pipeline_plugin_registry.val = Map([])
}

fn encode_pipeline_bundle(bundle : @v3.DanmakuBundle) -> Result[Bytes, String] {
  let r : Result[Bytes, Error] = try {
    let buf : Buffer = Buffer()
    bundle.write(buf)
    Ok(buf.to_bytes())
  } catch {
    e => Err(e)
  }
  match r {
    Ok(b) => Ok(b)
    Err(e) => Err(e.to_string())
  }
}

fn recompute_pipeline_digests(
  bundle : @v3.DanmakuBundle,
) -> @v3.DanmakuBundle {
  let records : Array[@v3.DanmakuRecord] = []
  for rec in bundle.records {
    match rec.data {
      Some(data) =>
        records.push({
          ..rec,
          content_digest: Some(@digest.semantic_digest(data)),
        })
      None => records.push(rec)
    }
  }
  { ..bundle, records }
}

fn pipeline_plugin_status_to_abi(
  status : @v3.PluginStatus,
) -> @abiv1.AbiStatus {
  match status {
    @v3.PluginStatus::PLUGIN_STATUS_OK => @abiv1.AbiStatus::ABI_STATUS_OK
    @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN
    | @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_METHOD =>
      @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP
    @v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT =>
      @abiv1.AbiStatus::ABI_STATUS_BUNDLE_DECODE_ERROR
    _ => @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR
  }
}

///| RunPipeline：按顺序执行插件步骤，返回最终 bundle 与每步 report。
pub fn handle_run_pipeline(
  req : @abiv1.RunPipelineRequest,
) -> @abiv1.Response {
  let mut bundle = match bundle_from_bytes(req.bundle) {
    Some(b) => b
    None =>
      return error_response(
        @abiv1.AbiStatus::ABI_STATUS_BUNDLE_DECODE_ERROR,
        "bundle decode failed",
      )
  }
  let created_at_ms = match req.created_at_ms {
    Some(v) => v
    None => 0UL
  }
  let every_step = match req.digest_mode {
    @abiv1.PipelineDigestMode::PIPELINE_DIGEST_EVERY_STEP => true
    _ => false
  }
  let mut cached : Bytes? = Some(req.bundle)
  let mut in_memory_ran = false
  let reports : Array[@abiv1.PipelineStepReport] = []
  for step in req.steps {
    match pipeline_plugin_registry.val.get(step.plugin_id) {
      Some(handler) => {
        match handler(bundle, step.method_, step.config, created_at_ms) {
          Ok(pair) => {
            let (next_bundle, report) = pair
            bundle = next_bundle
            cached = None
            in_memory_ran = true
            if every_step {
              bundle = recompute_pipeline_digests(bundle)
            }
            reports.push({
              plugin_id: step.plugin_id,
              method_: step.method_,
              report,
            })
          }
          Err(msg) =>
            return error_response(@abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR, msg)
        }
      }
      None => {
        let payload_bytes = match cached {
          Some(b) => b
          None =>
            match encode_pipeline_bundle(bundle) {
              Ok(b) => {
                cached = Some(b)
                b
              }
              Err(msg) =>
                return error_response(
                  @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
                  msg,
                )
            }
        }
        let plugin_req : @v3.PluginRequest = {
          ..@v3.PluginRequest::default(),
          plugin_id: step.plugin_id,
          method_: step.method_,
          payload: payload_bytes,
          config: step.config,
          created_at_ms,
        }
        let req_bytes = match encode_plugin_request(plugin_req) {
          Some(b) => b
          None =>
            return error_response(
              @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
              "plugin request encode failed: \{step.plugin_id}",
            )
        }
        let resp_bytes = match call_component(step.plugin_id, req_bytes, 0UL) {
          Some(b) => b
          None =>
            return error_response(
              @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP,
              "unknown plugin: \{step.plugin_id}",
            )
        }
        let plugin_resp = match decode_plugin_response(resp_bytes) {
          Some(r) => r
          None =>
            return error_response(
              @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
              "plugin response decode failed: \{step.plugin_id}",
            )
        }
        if plugin_resp.status != @v3.PluginStatus::PLUGIN_STATUS_OK {
          let msg = if plugin_resp.error.length() > 0 {
            plugin_resp.error
          } else {
            "plugin failed: \{step.plugin_id}"
          }
          return error_response(
            pipeline_plugin_status_to_abi(plugin_resp.status),
            msg,
          )
        }
        if plugin_resp.output_bundle.length() > 0 {
          bundle = match bundle_from_bytes(plugin_resp.output_bundle) {
            Some(b) => b
            None =>
              return error_response(
                @abiv1.AbiStatus::ABI_STATUS_BUNDLE_DECODE_ERROR,
                "plugin output bundle decode failed: \{step.plugin_id}",
              )
          }
          cached = Some(plugin_resp.output_bundle)
        } else {
          cached = Some(payload_bytes)
        }
        reports.push({
          plugin_id: step.plugin_id,
          method_: step.method_,
          report: plugin_resp.report,
        })
      }
    }
  }
  match req.digest_mode {
    @abiv1.PipelineDigestMode::PIPELINE_DIGEST_ONCE_AT_END =>
      if in_memory_ran {
        bundle = recompute_pipeline_digests(bundle)
        cached = None
      }
    @abiv1.PipelineDigestMode::PIPELINE_DIGEST_SKIP_FOR_VIEW => ()
    _ => ()
  }
  let final_bytes = match cached {
    Some(b) => b
    None =>
      match encode_pipeline_bundle(bundle) {
        Ok(b) => b
        Err(msg) =>
          return error_response(
            @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
            msg,
          )
      }
  }
  ok_response(
    @abiv1.Response_Payload::RunPipeline({
      bundle: final_bytes,
      step_reports: reports,
    }),
  )
}
