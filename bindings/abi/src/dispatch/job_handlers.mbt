// 可分片作业：JobStart / JobStep / JobAbort。
// budget_units == 0 时一次跑完；> 0 时每次 step 推进一次。

///| 一步的结果。
enum JobStepOutcome {
  Running
  Done(Bytes)
  DoneSession(UInt, UInt)
  Failed(@abiv1.AbiStatus, String)
}

///| 可跨请求存活的作业。
pub(open) trait ActiveJob {
  component_id(self : Self) -> String
  step(self : Self, budget : Int) -> JobStepOutcome
  abort(self : Self) -> Unit
}

///| 合并作业：包装 @processing.MergeRun。
priv struct MergeJob {
  run : Ref[@processing.MergeRun]
}

impl ActiveJob for MergeJob with fn component_id(_self) -> String {
  "merge"
}

impl ActiveJob for MergeJob with fn step(self, budget : Int) -> JobStepOutcome {
  match self.run.val.step(budget) {
    @processing.MergeStep::Running => JobStepOutcome::Running
    @processing.MergeStep::Done(bytes) => JobStepOutcome::Done(bytes)
    @processing.MergeStep::Failed(msg) => JobStepOutcome::Failed(
      @abiv1.AbiStatus::ABI_STATUS_CONVERT_ERROR,
      msg,
    )
  }
}

impl ActiveJob for MergeJob with fn abort(self) -> Unit {
  self.run.val.abort()
}

priv enum ImportFinishStage {
  PendingDedupe
  PendingSerialize
  Finished
}

///| Whole 导入后处理作业：包装 @import_session.ImportSession。
///| finish_parse 已在 START 前完成；本作业按 DEDUPE / SERIALIZE 分步推进，不消费输出缓冲。
priv struct ImportFinishJob {
  session : Ref[@import_session.ImportSession]
  stage : Ref[ImportFinishStage]
}

impl ActiveJob for ImportFinishJob with fn component_id(_self) -> String {
  "import_finish"
}

impl ActiveJob for ImportFinishJob with fn step(self, _budget : Int) -> JobStepOutcome {
  match self.stage.val {
    ImportFinishStage::PendingDedupe => {
      self.session.val.postprocess_dedupe()
      match self.session.val.peek_error() {
        Some(e) => JobStepOutcome::Failed(@abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR, e)
        None => {
          self.stage.val = ImportFinishStage::PendingSerialize
          JobStepOutcome::Running
        }
      }
    }
    ImportFinishStage::PendingSerialize => {
      self.session.val.postprocess_serialize()
      match self.session.val.peek_error() {
        Some(e) => JobStepOutcome::Failed(@abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR, e)
        None => {
          self.stage.val = ImportFinishStage::Finished
          JobStepOutcome::DoneSession(
            self.session.val.record_count().reinterpret_as_uint(),
            self.session.val.output_length().reinterpret_as_uint(),
          )
        }
      }
    }
    ImportFinishStage::Finished =>
      JobStepOutcome::DoneSession(
        self.session.val.record_count().reinterpret_as_uint(),
        self.session.val.output_length().reinterpret_as_uint(),
      )
  }
}

impl ActiveJob for ImportFinishJob with fn abort(self) -> Unit {
  ignore(self)
}

///| 可分片组件作业：包装 begin / step / abort 回调。
priv struct ComponentJob {
  component_id_ : String
  step_fn : (Int32) -> Bytes
  abort_fn : () -> Unit
}

impl ActiveJob for ComponentJob with fn component_id(self) -> String {
  self.component_id_
}

impl ActiveJob for ComponentJob with fn step(self, budget : Int) -> JobStepOutcome {
  let frame = (self.step_fn)(budget)
  if frame.length() == 0 {
    return JobStepOutcome::Failed(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "job step failed: \{self.component_id_}",
    )
  }
  match frame[0] {
    b'\x00' => JobStepOutcome::Running
    b'\x02' => JobStepOutcome::Failed(
      @abiv1.AbiStatus::ABI_STATUS_CONVERT_ERROR,
      @utf8.decode_lossy(Bytes::from_iter(frame[1:].to_array().iter())),
    )
    _ => JobStepOutcome::Done(Bytes::from_iter(frame[1:].to_array().iter()))
  }
}

impl ActiveJob for ComponentJob with fn abort(self) -> Unit {
  (self.abort_fn)()
}

///| 注册表：组件 id → (begin, step, abort)。
///| begin 返回 u32_be(总单位数)，0 表示不可分片；step 返回内部帧：
///|   0 = running，1 + payload = done，2 + error-utf8 = error。
let component_jobs : Ref[
  Map[String, ((Bytes, Bytes) -> Bytes, (Int32) -> Bytes, () -> Unit)],
] = Ref(Map([]))

///| 注册可分片组件（full 组合包与 JS 宿主包装层使用）。
pub fn register_component_job(
  id : String,
  begin : (Bytes, Bytes) -> Bytes,
  step : (Int32) -> Bytes,
  abort : () -> Unit,
) -> Unit {
  component_jobs.val[id] = (begin, step, abort)
}

///| 活动作业表：句柄 → 作业对象。
let active_jobs : Ref[Map[UInt, &ActiveJob]] = Ref(Map([]))
let job_next_handle : Ref[UInt] = Ref(1U)

///| 把作业存入活动表。
fn install_job(job : &ActiveJob) -> UInt {
  let handle = job_next_handle.val
  job_next_handle.val = handle + 1U
  active_jobs.val[handle] = job
  handle
}

///| 推进一次作业。
fn step_once(handle : UInt, budget : Int) -> JobStepOutcome {
  match active_jobs.val.get(handle) {
    None => JobStepOutcome::Failed(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "未知 job_handle",
    )
    Some(job) => job.step(budget)
  }
}

///| 释放作业（完成/中止时调用）。
fn release_job(handle : UInt, do_abort : Bool) -> Unit {
  match active_jobs.val.get(handle) {
    Some(job) => {
      if do_abort {
        job.abort()
      }
      active_jobs.val.remove(handle)
    }
    None => ()
  }
}

///| 把一步结果转成 Response；budget=0 时循环推进到完成。
fn run_job(handle : UInt, budget : UInt) -> @abiv1.Response {
  if budget == 0U {
    let mut steps = 0
    while steps < 1000000 {
      let outcome = step_once(handle, -1)
      match outcome {
        JobStepOutcome::Running => steps += 1
        JobStepOutcome::Done(_) | JobStepOutcome::DoneSession(_, _) | JobStepOutcome::Failed(_, _) =>
          return finish_job(handle, outcome)
      }
    }
    return error_response(
      @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
      "job step limit exceeded",
    )
  }
  finish_job(handle, step_once(handle, budget.reinterpret_as_int()))
}

///| 把结果转成 Response 并释放已完成的作业。
fn finish_job(handle : UInt, outcome : JobStepOutcome) -> @abiv1.Response {
  match outcome {
    JobStepOutcome::Running =>
      { ..@abiv1.Response::default(), status: @abiv1.AbiStatus::ABI_STATUS_IN_PROGRESS, payload: @abiv1.Response_Payload::JobProgress({ job_handle: handle, }), }
    JobStepOutcome::Failed(status, msg) => {
      release_job(handle, true)
      error_response(status, msg)
    }
    JobStepOutcome::DoneSession(record_count, output_length) => {
      release_job(handle, false)
      ok_response(
        @abiv1.Response_Payload::SessionFinish({
          record_count,
          done: true,
          output_length,
        }),
      )
    }
    JobStepOutcome::Done(bytes) => {
      release_job(handle, false)
      ok_bytes(bytes)
    }
  }
}

///| JobStart：按 target 构造作业。budget_units == 0 时一次跑完。
fn handle_job_start_inner(req : @abiv1.JobStartRequest) -> @abiv1.Response {
  match req.target {
    @abiv1.JobStartRequest_Target::Merge(merge) => {
      let run : Ref[@processing.MergeRun] = Ref(@processing.MergeRun::new(
        merge.bundles,
        merge.dedupe,
      ))
      let job : &ActiveJob = MergeJob::{ run, }
      run_job(install_job(job), req.budget_units)
    }
    @abiv1.JobStartRequest_Target::ImportFinish(finish) => {
      let session = match import_session_of(finish.handle) {
        Some(s) => s
        None => return error_response(
          @abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR,
          "未知 import handle",
        )
      }
      let seed = session.resolve_seed().reinterpret_as_uint64()
      session.finish_parse(registry_for_seed(seed))
      match session.peek_error() {
        Some(e) => return error_response(@abiv1.AbiStatus::ABI_STATUS_INTERNAL_ERROR, e)
        None => ()
      }
      let job : &ActiveJob = ImportFinishJob::{
        session: Ref(session),
        stage: Ref(ImportFinishStage::PendingDedupe),
      }
      let handle = install_job(job)
      if req.budget_units == 0U {
        run_job(handle, 0U)
      } else {
        finish_job(handle, JobStepOutcome::Running)
      }
    }
    @abiv1.JobStartRequest_Target::ComponentCall(call) => {
      match component_jobs.val.get(call.component_id) {
        Some((begin, step, abort)) => {
          ignore(begin(call.payload, call.config))
          let job : &ActiveJob = ComponentJob::{
            component_id_: call.component_id,
            step_fn: step,
            abort_fn: abort,
          }
          run_job(install_job(job), req.budget_units)
        }
        None =>
          match call_component(call.component_id, call.payload, call.import_seed, config=call.config) {
            Some(bytes) => ok_bytes(bytes)
            None => error_response(
              @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP,
              "unknown component: \{call.component_id}",
            )
          }
      }
    }
    _ => error_response(
      @abiv1.AbiStatus::ABI_STATUS_UNSUPPORTED_OP,
      "JobStart.target 未设置",
    )
  }
}

///| JobStep：推进已有作业。
pub fn handle_job_step(req : @abiv1.JobStepRequest) -> @abiv1.Response {
  run_job(req.job_handle, req.budget_units)
}

///| JobAbort：中止并释放作业。
pub fn handle_job_abort(req : @abiv1.JobAbortRequest) -> @abiv1.Response {
  release_job(req.job_handle, true)
  ok_response(@abiv1.Response_Payload::NotSet)
}

///| JobStart 入口（env 不参与作业构造）。
pub fn handle_job_start(req : @abiv1.JobStartRequest) -> @abiv1.Response {
  handle_job_start_inner(req)
}
