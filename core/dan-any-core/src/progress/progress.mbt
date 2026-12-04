// 全局进度通道：core 内的计算代码在计算过程中同步上报进度，
// 宿主通过 ABI 注册回调；四目标共享同一份实现。
//
// 与「响应里填 N/N」不同：这里在循环内调用，调用方能在同步 API 返回前
// 收到 0→1→2→…→N 的逐步事件。

///| 全局进度回调（按插件名区分；空=无监听）。
let progress_sinks : Ref[Map[String, (Int, Int) -> Unit]] = Ref(Map([]))
///| 通配进度回调（插件模块级 set_progress_callback 使用）。
let wildcard_sink : Ref[((Int, Int) -> Unit)?] = Ref(None)

///| 宿主注册进度监听（name 如 plugin id / "export"）。
pub fn register_progress_sink(name : String, sink : (Int, Int) -> Unit) -> Unit {
  progress_sinks.val[name] = sink
}

///| 宿主注销进度监听。
pub fn unregister_progress_sink(name : String) -> Unit {
  progress_sinks.val.remove(name)
}

///| 计算过程中调用：上报 processed/total；总数为 0 表示未知。
pub fn report_progress(name : String, processed : Int, total : Int) -> Unit {
  match progress_sinks.val.get(name) {
    Some(sink) => sink(processed, total)
    None => match wildcard_sink.val {
      Some(sink) => sink(processed, total)
      None => ()
    }
  }
}

///| 注册通配进度回调（无名字匹配时兜底）。
pub fn set_wildcard_sink(sink : (Int, Int) -> Unit) -> Unit {
  wildcard_sink.val = Some(sink)
}

///| 是否存在监听器（避免无监听时的形参构造成本）。
pub fn has_progress_sink(name : String) -> Bool {
  progress_sinks.val.contains(name)
}

///| 当前计算名（由 run_plugin 设置，compute 内部 report_current 使用）。
let current_name : Ref[String] = Ref("")

///| 设置当前计算名（进入插件调用时）。
pub fn set_current_name(name : String) -> Unit { current_name.val = name }

///| 上报当前计算的进度（compute 内部调用）。
pub fn report_current(processed : Int, total : Int) -> Unit {
  report_progress(current_name.val, processed, total)
}

// 批量计算（transformer export）进度：每次 export 以 begin_batch 设总数，
// 循环内 report_advance 逐条推进。与 report_current 共用 current_name 通道，
// 但把「当前 processed/total」放到模块级，调用点只需一行且不必自持计数器。

///| 当前批量进度（processed, total）；由 begin_batch 初始化。
let batch_progress : Ref[(Int, Int)] = Ref((0, 0))

///| 开始一次批量计算：记录总数并上报 0/total。
pub fn begin_batch(total : Int) -> Unit {
  batch_progress.val = (0, total)
  report_current(0, total)
}

///| 推进一条记录：processed +1；每 100 条及最后一条上报（与插件节流一致）。
pub fn report_advance() -> Unit {
  let (processed, total) = batch_progress.val
  let next = processed + 1
  batch_progress.val = (next, total)
  if next % 100 == 0 || next == total {
    report_current(next, total)
  }
}

///| 收尾：未上报到 total 时补一个 final 事件（无记录循环的 transformer 也保证 N/N）。
pub fn finish_batch() -> Unit {
  let (processed, total) = batch_progress.val
  if processed < total {
    report_current(total, total)
  }
}
