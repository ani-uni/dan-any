// 分片合并 job：按输入批次推进，每片解码并并入 MergeAccumulator。
// 与同步 merge_import_batches 共用同一累加器，输出逐字节一致。

///| 一步的结果：Running = 还有批次未处理；Done = 已编码完成；Failed = 错误文本。
pub(all) enum MergeStep {
  Running
  Done(Bytes)
  Failed(String)
}

///| 可跨 ABI 请求存活的合并运行状态。字段私有，调用方只通过 step/abort 推进。
pub struct MergeRun {
  inputs : Array[Bytes]
  dedupe : Bool
  acc : MergeAccumulator
  mut next : Int
  mut finished : Bool
}

///| 创建运行并开启 PROGRESS_OPERATION_MERGE。
pub fn MergeRun::new(inputs : Array[Bytes], dedupe : Bool) -> MergeRun {
  @progress.begin_merge(inputs.length(), true)
  {
    inputs,
    dedupe,
    acc: MergeAccumulator::new(),
    next: 0,
    finished: false,
  }
}

fn merge_error_message(e : MergeError) -> String {
  match e {
    MergeError::RecordIdCollision(id) => "record id 冲突: \{id}"
  }
}

fn encode_merged(batch : @v3.DanmakuBundle) -> Result[Bytes, String] {
  let buf : Buffer = Buffer()
  let r : Result[Unit, Error] = try {
    batch.write(buf)
    Ok(())
  } catch {
    e => Err(e)
  }
  match r {
    Ok(_) => Ok(buf.to_bytes())
    Err(e) => Err("DanmakuBundle 编码失败: \{e}")
  }
}

///| 推进至多 budget 个输入批次；全部处理完后合并、编码并返回 Done。
pub fn MergeRun::step(self : MergeRun, budget : Int) -> MergeStep {
  if self.finished {
    return Failed("merge run 已完成")
  }
  let limit = if budget <= 0 { 1 } else { budget }
  let mut handled = 0
  while handled < limit && self.next < self.inputs.length() {
    let bytes = self.inputs[self.next]
    let batch = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(bytes)) catch {
      e => return Failed("DanmakuBundle 解码失败: \{e}")
    }
    let added : Result[Unit, MergeError] = try Ok(self.acc.add_batch(batch)) catch {
      e => Err(e)
    }
    match added {
      Ok(_) => ()
      Err(e) => {
        @progress.abort_run("merge failed")
        return Failed(merge_error_message(e))
      }
    }
    self.next += 1
    handled += 1
    @progress.advance(1UL)
  }
  if self.next < self.inputs.length() {
    return Running
  }
  self.finished = true
  @progress.merge_serialize()
  let (merged, _report) = self.acc.finish(self.dedupe)
  match encode_merged(merged) {
    Ok(bytes) => {
      @progress.finish_run()
      Done(bytes)
    }
    Err(e) => {
      @progress.abort_run(e)
      Failed(e)
    }
  }
}

///| 放弃运行（OP_JOB_ABORT）。
pub fn MergeRun::abort(self : MergeRun) -> Unit {
  self.finished = true
  @progress.abort_run("merge aborted")
}
