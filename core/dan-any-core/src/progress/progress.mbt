// 全局进度状态：core 内的计算代码在计算过程中同步写入**一份**状态，
// 宿主有两个视图：同步回调（JS 宿主）与快照（Response.progress_state / WASM 宿主）。
// 四目标共享同一份实现。
//
// 与「响应里填 N/N」不同：这里在循环内更新，调用方能在同步 API 返回前收到逐步事件；
// WASM 无法回调宿主，同一份状态随每条响应（以及分片的每一片）返回。

///| 全局进度回调（按插件名区分；空=无监听）。
let progress_sinks : Ref[Map[String, (Int, Int) -> Unit]] = Ref(Map([]))

///| 通配进度回调（插件/transformer 模块级 set_progress_callback 使用）。
let wildcard_sink : Ref[((Int, Int) -> Unit)?] = Ref(None)

///| 一次运行的完整状态。字段都是 mut，便于原地上报。
priv struct RunState {
  operation : @abiv1.ProgressOperation
  mut phase : @abiv1.ProgressPhase
  phase_plan : Array[@abiv1.ProgressPhase]
  mut phase_index : UInt
  mut unit : @abiv1.ProgressUnit
  mut processed : UInt64
  mut total : UInt64
  mut component_id : String
  plugin_id : String
  method_name : String
  job_index : UInt
  started_ms : UInt64
  mut revision : UInt64
  mut message : String
  resumable : Bool
  ///| 导入 PARSE 阶段的批次嵌套深度（raw 还原等会二次调用 import_bytes）。
  mut import_batch_depth : Int
}

///| 当前运行（最近一次 begin 的运行）；None = 没有在跑的操作。
let current_run : Ref[RunState?] = Ref(None)

///| 快照版本号：单调递增，宿主据此判断是否有新进展。
let revision_seq : Ref[UInt64] = Ref(0UL)

fn next_revision() -> UInt64 {
  revision_seq.val = revision_seq.val + 1UL
  revision_seq.val
}

fn int_to_u64(n : Int) -> UInt64 {
  if n <= 0 {
    0UL
  } else {
    n.to_int64().reinterpret_as_uint64()
  }
}

///| 把快照里的计数转回回调用的 Int（计数不会超过 Int 范围；超界按上限收敛）。
fn u64_to_int(v : UInt64) -> Int {
  let max = 4294967295UL
  if v > max {
    max.to_int()
  } else {
    v.to_int()
  }
}

///| 宿主注册进度监听（name 如 plugin id / "export"）。
pub fn register_progress_sink(name : String, sink : (Int, Int) -> Unit) -> Unit {
  progress_sinks.val[name] = sink
}

///| 宿主注销进度监听。
pub fn unregister_progress_sink(name : String) -> Unit {
  progress_sinks.val.remove(name)
}

///| 回调视图：上报 processed/total；总数为 0 表示未知。
pub fn report_progress(name : String, processed : Int, total : Int) -> Unit {
  match progress_sinks.val.get(name) {
    Some(sink) => sink(processed, total)
    None =>
      match wildcard_sink.val {
        Some(sink) => sink(processed, total)
        None => ()
      }
  }
}

///| 注册通配进度回调（无名字匹配时兜底）。
pub fn set_wildcard_sink(sink : (Int, Int) -> Unit) -> Unit {
  wildcard_sink.val = Some(sink)
}

///| 是否存在监听器（含通配）。
pub fn has_progress_sink(name : String) -> Bool {
  progress_sinks.val.contains(name) || wildcard_sink.val is Some(_)
}

///| 当前计算名（由 run_plugin 设置，compute 内部 report_current 使用）。
let current_name : Ref[String] = Ref("")

///| 设置当前计算名（进入插件调用时）。
pub fn set_current_name(name : String) -> Unit {
  current_name.val = name
  match current_run.val {
    Some(run) => run.message = name
    None => ()
  }
}

///| 把状态推进到 (processed, total) 并触发一次回调（节流由调用方负责）。
fn emit(processed : UInt64, total : UInt64) -> Unit {
  report_progress(current_name.val, u64_to_int(processed), u64_to_int(total))
}

///| 上报当前计算的进度（compute 内部调用）。
pub fn report_current(processed : Int, total : Int) -> Unit {
  let p = int_to_u64(processed)
  let t = int_to_u64(total)
  match current_run.val {
    Some(run) => {
      run.processed = p
      run.total = t
      run.revision = next_revision()
    }
    None => ()
  }
  emit(p, t)
}

// ---------------------------------------------------------------------------
// 统一状态机：begin_run / enter_phase / set_total / advance / finish / abort。
// 生成包装层与流式分发调用这些函数；transformer/插件的循环继续用
// begin_batch / report_advance（它们现在只是状态机的视图）。

///| 开始一次运行。已在跑时会被新运行替换（快照只保留最近一次运行）。
pub fn begin_run(
  operation : @abiv1.ProgressOperation,
  component_id : String,
  plugin_id : String,
  method_name : String,
  unit : @abiv1.ProgressUnit,
  total : Int,
  phase_plan : Array[@abiv1.ProgressPhase],
  job_index : UInt,
  resumable : Bool,
) -> Unit {
  let first = match phase_plan.length() {
    0 => @abiv1.PROGRESS_PHASE_QUEUED
    _ => phase_plan[0]
  }
  current_run.val = Some({
    operation,
    phase: first,
    phase_plan,
    phase_index: 0U,
    unit,
    processed: 0UL,
    total: int_to_u64(total),
    component_id,
    plugin_id,
    method_name,
    job_index,
    started_ms: now_ms(),
    revision: next_revision(),
    message: "",
    resumable,
    import_batch_depth: 0,
  })
}

///| 进入阶段：按 phase_plan 里的位置推进下标；不在计划里的阶段也接受（下标保持不变）。
pub fn enter_phase(phase : @abiv1.ProgressPhase, message : String) -> Unit {
  match current_run.val {
    Some(run) => {
      run.phase = phase
      run.message = message
      let mut index = 0U
      for p in run.phase_plan {
        if p == phase {
          run.phase_index = index
        }
        index = index + 1U
      }
      run.revision = next_revision()
    }
    None => ()
  }
}

///| 设置本轮的总量与口径（总量在解析完成前未知时，先报 processed）。
pub fn set_total(unit : @abiv1.ProgressUnit, total : Int) -> Unit {
  match current_run.val {
    Some(run) => {
      run.unit = unit
      run.total = int_to_u64(total)
      run.revision = next_revision()
    }
    None => ()
  }
}

///| 设置记录数总量（包装层用，避免为枚举值 import abi proto）。
pub fn set_records_total(total : Int) -> Unit {
  set_total(@abiv1.PROGRESS_UNIT_RECORDS, total)
}

///| 推进计数器（不触发回调；回调由 report_advance 节流触发）。
pub fn advance(units : UInt64) -> Unit {
  match current_run.val {
    Some(run) => {
      run.processed = run.processed + units
      run.revision = next_revision()
    }
    None => ()
  }
}

///| 结束运行：阶段置 DONE，未达 total 时补到 total。
pub fn finish_run() -> Unit {
  match current_run.val {
    Some(run) => {
      if run.total > 0UL && run.processed < run.total {
        run.processed = run.total
      }
      run.phase = @abiv1.PROGRESS_PHASE_DONE
      run.phase_index = if run.phase_plan.length() == 0 {
        0U
      } else {
        run.phase_plan.length().reinterpret_as_uint() - 1U
      }
      run.message = ""
      run.revision = next_revision()
      // 不在这里补发事件：finish_batch 已经保证 N/N；阶段变化由快照承载。
    }
    None => ()
  }
}

///| 运行失败：阶段置 ERROR 并记录原因。
pub fn abort_run(message : String) -> Unit {
  match current_run.val {
    Some(run) => {
      run.phase = @abiv1.PROGRESS_PHASE_ERROR
      run.message = message
      run.revision = next_revision()
      emit(run.processed, run.total)
    }
    None => ()
  }
}

///| 清空当前运行（宿主在作业之间重置）。
pub fn clear_run() -> Unit {
  current_run.val = None
}

///| 是否有运行在跑（快照里 operation 非 UNSPECIFIED 即有）。
pub fn run_active() -> Bool {
  match current_run.val {
    Some(run) => run.operation != @abiv1.PROGRESS_OPERATION_UNSPECIFIED
    None => false
  }
}

///| 当前快照。没有运行过时返回全默认值（operation = UNSPECIFIED）。
pub fn snapshot() -> @abiv1.ProgressState {
  match current_run.val {
    None => @abiv1.ProgressState::default()
    Some(run) => {
      let now = now_ms()
      let elapsed = if now > run.started_ms { now - run.started_ms } else { 0UL }
      {
        operation: run.operation,
        phase: run.phase,
        phase_plan: run.phase_plan,
        phase_index: run.phase_index,
        unit: run.unit,
        processed: run.processed,
        total: run.total,
        component_id: run.component_id,
        plugin_id: run.plugin_id,
        method_: run.method_name,
        job_index: run.job_index,
        elapsed_ms: elapsed,
        revision: run.revision,
        message: run.message,
        resumable: run.resumable,
      }
    }
  }
}

// ---------------------------------------------------------------------------
// 便捷入口：生成包装层按操作类型调用，阶段流程写在这一处。

///| 单次导入：识别 → 解压 → 解析 → 映射。
///| 若当前已在同一组件的导入/流式会话里（统一 ImportSession 或旧 STREAM 会在
///| FINISH 时调用 component_import），不另起运行，只把阶段推进到 PARSE；
///| 返回 true 表示复用了外层运行。
pub fn begin_import(component_id : String, job_index : UInt) -> Bool {
  match current_run.val {
    Some(run) =>
      if (run.component_id == component_id &&
        (run.operation == @abiv1.PROGRESS_OPERATION_STREAM ||
          run.operation == @abiv1.PROGRESS_OPERATION_IMPORT)) {
        enter_phase(@abiv1.PROGRESS_PHASE_PARSE, "")
        set_total(@abiv1.PROGRESS_UNIT_RECORDS, 0)
        return true
      }
    None => ()
  }
  begin_run(
    @abiv1.PROGRESS_OPERATION_IMPORT,
    component_id,
    "",
    "",
    @abiv1.PROGRESS_UNIT_RECORDS,
    0,
    [
      @abiv1.PROGRESS_PHASE_DETECT,
      @abiv1.PROGRESS_PHASE_DECODE,
      @abiv1.PROGRESS_PHASE_PARSE,
      @abiv1.PROGRESS_PHASE_MAP,
    ],
    job_index,
    false,
  )
  false
}

///| 单次导出：序列化（记录循环在 report_advance 里推进）。
pub fn begin_export(component_id : String, total : Int, resumable : Bool) -> Unit {
  begin_run(
    @abiv1.PROGRESS_OPERATION_EXPORT,
    component_id,
    "",
    "",
    @abiv1.PROGRESS_UNIT_RECORDS,
    total,
    [@abiv1.PROGRESS_PHASE_SERIALIZE],
    0U,
    resumable,
  )
  enter_phase(@abiv1.PROGRESS_PHASE_SERIALIZE, "")
}

///| 多批次合并：合并 → 序列化。total = 输入批次数。
pub fn begin_merge(total : Int, resumable : Bool) -> Unit {
  begin_run(
    @abiv1.PROGRESS_OPERATION_MERGE,
    "",
    "",
    "",
    @abiv1.PROGRESS_UNIT_STEPS,
    total,
    [@abiv1.PROGRESS_PHASE_MERGE, @abiv1.PROGRESS_PHASE_SERIALIZE],
    0U,
    resumable,
  )
  enter_phase(@abiv1.PROGRESS_PHASE_MERGE, "merge")
}

///| 合并进入序列化阶段（全部批次已并入累加器）。
pub fn merge_serialize() -> Unit {
  enter_phase(@abiv1.PROGRESS_PHASE_SERIALIZE, "serialize")
}

///| 插件方法：通用计算阶段。
pub fn begin_plugin(plugin_id : String, method_name : String, total : Int) -> Unit {
  begin_run(
    @abiv1.PROGRESS_OPERATION_PLUGIN,
    "",
    plugin_id,
    method_name,
    @abiv1.PROGRESS_UNIT_RECORDS,
    total,
    [@abiv1.PROGRESS_PHASE_PROCESS],
    0U,
    false,
  )
  enter_phase(@abiv1.PROGRESS_PHASE_PROCESS, "")
}

///| 流式会话：识别 → 解压 → 解析 → 映射 → 去重 → 序列化。
pub fn begin_stream(adapter_id : String, job_index : UInt) -> Unit {
  begin_run(
    @abiv1.PROGRESS_OPERATION_STREAM,
    adapter_id,
    "",
    "",
    @abiv1.PROGRESS_UNIT_BYTES,
    0,
    [
      @abiv1.PROGRESS_PHASE_DETECT,
      @abiv1.PROGRESS_PHASE_DECODE,
      @abiv1.PROGRESS_PHASE_PARSE,
      @abiv1.PROGRESS_PHASE_MAP,
      @abiv1.PROGRESS_PHASE_DEDUPE,
      @abiv1.PROGRESS_PHASE_SERIALIZE,
    ],
    job_index,
    false,
  )
}

///| 导入会话（P0 Whole 兜底；后续增量解析共用同一操作与阶段）：
///| 识别 → 解压 → 解析 → 映射 → 去重 → 序列化。总字节数已知时按输入字节报进度。
pub fn begin_import_session(
  adapter_id : String,
  job_index : UInt,
  total_bytes : Int64,
) -> Unit {
  begin_run(
    @abiv1.PROGRESS_OPERATION_IMPORT,
    adapter_id,
    "",
    "",
    @abiv1.PROGRESS_UNIT_BYTES,
    total_bytes.to_int(),
    [
      @abiv1.PROGRESS_PHASE_DETECT,
      @abiv1.PROGRESS_PHASE_DECODE,
      @abiv1.PROGRESS_PHASE_PARSE,
      @abiv1.PROGRESS_PHASE_MAP,
      @abiv1.PROGRESS_PHASE_DEDUPE,
      @abiv1.PROGRESS_PHASE_SERIALIZE,
    ],
    job_index,
    false,
  )
  enter_phase(@abiv1.PROGRESS_PHASE_DETECT, "")
}

///| 阶段进入的便捷入口（CLI 等不 import abi proto 的调用方使用）。
pub fn enter_detect() -> Unit {
  enter_phase(@abiv1.PROGRESS_PHASE_DETECT, "")
}

pub fn enter_parse() -> Unit {
  enter_phase(@abiv1.PROGRESS_PHASE_PARSE, "")
}

pub fn enter_dedupe() -> Unit {
  enter_phase(@abiv1.PROGRESS_PHASE_DEDUPE, "")
}

pub fn enter_serialize() -> Unit {
  enter_phase(@abiv1.PROGRESS_PHASE_SERIALIZE, "")
}

///| 阶段/操作的短标签（CLI 进度条用）。
pub fn phase_label(phase : @abiv1.ProgressPhase) -> String {
  match phase {
    @abiv1.PROGRESS_PHASE_QUEUED => "queued"
    @abiv1.PROGRESS_PHASE_DETECT => "detect"
    @abiv1.PROGRESS_PHASE_DECODE => "decode"
    @abiv1.PROGRESS_PHASE_PARSE => "parse"
    @abiv1.PROGRESS_PHASE_MAP => "map"
    @abiv1.PROGRESS_PHASE_DEDUPE => "dedupe"
    @abiv1.PROGRESS_PHASE_SERIALIZE => "serialize"
    @abiv1.PROGRESS_PHASE_IO => "io"
    @abiv1.PROGRESS_PHASE_PROCESS => "process"
    @abiv1.PROGRESS_PHASE_DONE => "done"
    @abiv1.PROGRESS_PHASE_ERROR => "error"
    _ => ""
  }
}

///| 适配器检测：total = 实际会尝试的适配器数；processed = 已测试完的数量。
pub fn begin_detect(total : Int) -> Unit {
  begin_run(
    @abiv1.PROGRESS_OPERATION_DETECT,
    "",
    "",
    "",
    @abiv1.PROGRESS_UNIT_STEPS,
    total,
    [@abiv1.PROGRESS_PHASE_DETECT],
    0U,
    false,
  )
}

///| 标记当前正在测试的适配器（component_id 与 message 同值，供界面显示）。
pub fn detect_adapter(id : String) -> Unit {
  match current_run.val {
    Some(run) => {
      run.component_id = id
      run.message = id
      run.phase = @abiv1.PROGRESS_PHASE_DETECT
      run.revision = next_revision()
    }
    None => ()
  }
}

///| 结束运行但保留真实 processed（不补到 total）：用于命中即停的 detect。
pub fn finish_run_exact() -> Unit {
  match current_run.val {
    Some(run) => {
      run.phase = @abiv1.PROGRESS_PHASE_DONE
      run.phase_index = if run.phase_plan.length() == 0 {
        0U
      } else {
        run.phase_plan.length().reinterpret_as_uint() - 1U
      }
      run.message = ""
      run.revision = next_revision()
    }
    None => ()
  }
}

///| core/processing 工具：单步。
pub fn begin_processing(name : String) -> Unit {
  begin_run(
    @abiv1.PROGRESS_OPERATION_PARSE,
    name,
    "",
    "",
    @abiv1.PROGRESS_UNIT_STEPS,
    1,
    [@abiv1.PROGRESS_PHASE_PROCESS],
    0U,
    false,
  )
  enter_phase(@abiv1.PROGRESS_PHASE_PROCESS, "")
}

// 批量计算（transformer export）进度：每次 export 以 begin_batch 设总数，
// 循环内 report_advance 逐条推进。调用点只需一行且不必自持计数器。

///| 开始一次批量计算。没有 begin_run 时（如 CLI 直接调 transformer）
///| 自动补一个 EXPORT 运行，保证回调与快照口径一致。
pub fn begin_batch(total : Int) -> Unit {
  if current_run.val is None {
    begin_export("", total, false)
  }
  set_total(@abiv1.PROGRESS_UNIT_RECORDS, total)
  match current_run.val {
    Some(run) => {
      run.processed = 0UL
      run.revision = next_revision()
    }
    None => ()
  }
  report_current(0, total)
}

///| 推进一条记录：processed +1；每 100 条及最后一条上报（与插件节流一致）。
pub fn report_advance() -> Unit {
  match current_run.val {
    Some(run) => {
      let next = run.processed + 1UL
      run.processed = next
      run.revision = next_revision()
      if next % 100UL == 0UL || next == run.total {
        report_progress(current_name.val, u64_to_int(next), u64_to_int(run.total))
      }
    }
    None => ()
  }
}

///| 开始导入 PARSE 阶段的批次计数。只在 IMPORT 运行里生效；嵌套调用（如 ASS raw
///| 还原内部再调别的 adapter.import_bytes）只增加深度，不重置外层进度。
pub fn begin_import_batch(total : Int) -> Unit {
  match current_run.val {
    Some(run) =>
      if run.operation == @abiv1.PROGRESS_OPERATION_IMPORT {
        run.import_batch_depth = run.import_batch_depth + 1
        if run.import_batch_depth == 1 {
          set_total(@abiv1.PROGRESS_UNIT_RECORDS, total)
          run.processed = 0UL
          run.revision = next_revision()
          report_current(0, total)
        }
      }
    None => ()
  }
}

///| 结束导入 PARSE 阶段的批次计数；嵌套调用只减深度。
pub fn finish_import_batch() -> Unit {
  match current_run.val {
    Some(run) =>
      if run.operation == @abiv1.PROGRESS_OPERATION_IMPORT && run.import_batch_depth > 0 {
        run.import_batch_depth = run.import_batch_depth - 1
        if run.import_batch_depth == 0 && run.processed < run.total {
          run.processed = run.total
          run.revision = next_revision()
          report_progress(current_name.val, u64_to_int(run.total), u64_to_int(run.total))
        }
      }
    None => ()
  }
}

///| 收尾：未上报到 total 时补一个 final 事件（无记录循环的 transformer 也保证 N/N）。
pub fn finish_batch() -> Unit {
  match current_run.val {
    Some(run) => {
      if run.processed < run.total {
        run.processed = run.total
        run.revision = next_revision()
        report_progress(
          current_name.val,
          u64_to_int(run.total),
          u64_to_int(run.total),
        )
      }
    }
    None => ()
  }
}
