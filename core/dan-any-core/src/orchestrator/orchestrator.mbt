// 确定性作业驱动（target-neutral）。
//
// 注意：这是**同步串行**驱动，不提供并行。并行由宿主层实现（JS/WASM 的
// `bindings/npm-shared/src/parallel.ts` 已提供有界并发 + 按 index 排序）。
// native 侧未接入 OS 线程：MoonBit 引用计数非原子，跨线程闭包捕获 Stack/Heap
// 对象（函数值、job payload）会产生数据竞争；owned_bytes 通道只能安全传字节，
// 不能替代整个执行器的所有权边界。见 memories/streaming-parallel-design.md。
// 本包只提供与执行策略无关的部分：作业 index、结果按 index 排序、
// 单作业错误隔离。core 不依赖任何线程/async 原语，四目标行为一致。

///| 单个作业：一个输入文件或一个自包含分段。
pub(all) struct Job[T] {
  index : Int
  payload : T
}

///| 单作业结果。
pub(all) struct JobResult {
  index : Int
  output : Bytes
  error : String?
}

///| 构造成功结果。
pub fn JobResult::ok(index : Int, output : Bytes) -> JobResult {
  { index, output, error: None }
}

///| 构造失败结果。
pub fn JobResult::fail(index : Int, error : String) -> JobResult {
  { index, output: b"", error: Some(error) }
}

///| 执行器：由宿主提供。当前 core 以同步方式逐个调用 run。
///| 并行语义需由宿主在 run 内部实现并保证与该 index 的串行结果一致。
pub(all) struct Executor[T] {
  run : (Job[T]) -> JobResult
}

///| 确定性串行驱动：按 index 顺序调用 executor，收集结果。
///| `max_in_flight` 保留为宿主参数但不在此层生效（当前无并行）。
pub fn[T] schedule(
  jobs : Array[Job[T]],
  executor : Executor[T],
  max_in_flight : Int,
) -> Array[JobResult] {
  ignore(max_in_flight) // 由宿主 executor 落实并发度；core 保持确定性
  let results : Array[JobResult] = []
  for job in jobs {
    let result = (executor.run)(job)
    results.push(result)
  }
  results
}

///| 按 index 排序（宿主若用并行 executor 乱序返回，调用本函数恢复确定性）。
pub fn sort_by_index(results : Array[JobResult]) -> Array[JobResult] {
  let out = copy(results)
  out.sort_by(fn(a, b) {
    if a.index < b.index {
      -1
    } else if a.index > b.index {
      1
    } else {
      0
    }
  })
  out
}

fn copy(results : Array[JobResult]) -> Array[JobResult] {
  let out : Array[JobResult] = []
  for r in results {
    out.push(r)
  }
  out
}

///| 拼接成功结果的输出帧流；失败作业的输出为空但不影响其他作业。
pub fn concat_outputs(results : Array[JobResult]) -> Bytes {
  let output : Buffer = Buffer()
  for r in results {
    match r.error {
      None => output.write_bytesview(r.output[:])
      Some(_) => ()
    }
  }
  output.to_bytes()
}
