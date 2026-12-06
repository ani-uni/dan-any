// native 多进程并行导入（条件编译；进程隔离堆，无跨线程引用计数问题）。
pub async fn parallel_import_native(
  adapter_id : String,
  pairs : Array[(String, String)],
  chunk_size : Int,
  progress : Bool,
) -> Unit {
  let cmd = @env.args()[0]
  @async.with_task_group() <| tg => {
    for (out, input) in pairs {
      tg.spawn_bg(allow_failure=true, () => {
        let proc = @process.spawn(
          tg,
          cmd,
          {
            let args = ["import", input, "--frames", "-a", adapter_id, "--chunk", "\{chunk_size}", "-o", out]
            if progress { args.push("--progress") }
            args
          },
          accepted_exit_code=(_ => true),
        )
        ignore(proc.wait())
      })
    }
  }
}
