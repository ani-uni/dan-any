//! 全局进度状态机的单元测试。

///|
fn reset_run() -> Unit {
  @progress.clear_run()
}

///|
test "统一状态：begin_run 写入操作/阶段流程/口径/身份，快照可读" {
  reset_run()
  @progress.begin_export("dan_any.transformer.bili-xml", 250, false)
  let s = @progress.snapshot()
  assert_eq(s.operation, @abiv1.ProgressOperation::PROGRESS_OPERATION_EXPORT)
  assert_eq(s.phase, @abiv1.ProgressPhase::PROGRESS_PHASE_SERIALIZE)
  assert_eq(s.phase_plan.length(), 1)
  assert_eq(s.unit, @abiv1.ProgressUnit::PROGRESS_UNIT_RECORDS)
  assert_eq(s.total, 250UL)
  assert_eq(s.processed, 0UL)
  assert_eq(s.component_id, "dan_any.transformer.bili-xml")
  assert_true(s.revision > 0UL)
}

///|
test "统一状态：enter_phase 推进 phase_index，finish_run 落到 DONE 与 N/N" {
  reset_run()
  @progress.begin_stream("dan_any.adapter.bili-xml", 3U)
  let s0 = @progress.snapshot()
  assert_eq(s0.phase_index, 0U)
  @progress.enter_phase(@abiv1.PROGRESS_PHASE_PARSE, "parse <d>")
  let s1 = @progress.snapshot()
  assert_eq(s1.phase, @abiv1.ProgressPhase::PROGRESS_PHASE_PARSE)
  assert_eq(s1.phase_index, 2U)
  assert_eq(s1.message, "parse <d>")
  assert_true(s1.revision > s0.revision)
  @progress.advance(40UL)
  @progress.finish_run()
  let s2 = @progress.snapshot()
  assert_eq(s2.phase, @abiv1.ProgressPhase::PROGRESS_PHASE_DONE)
  // 流式运行的总量未知（0），finish 不伪造总数，只保留已处理量。
  assert_eq(s2.processed, 40UL)
  assert_eq(s2.total, 0UL)
}

///|
test "统一状态：abort_run 记录 ERROR 与原因" {
  reset_run()
  @progress.begin_plugin("dan_any.plugin.detaolu", "run", 10)
  @progress.abort_run("boom")
  let s = @progress.snapshot()
  assert_eq(s.phase, @abiv1.ProgressPhase::PROGRESS_PHASE_ERROR)
  assert_eq(s.message, "boom")
}

///|
test "统一状态：没有运行过时快照是 UNSPECIFIED" {
  reset_run()
  let s = @progress.snapshot()
  assert_eq(s.operation, @abiv1.ProgressOperation::PROGRESS_OPERATION_UNSPECIFIED)
  assert_false(@progress.run_active())
}

///|
test "回调视图与快照一致：begin_batch/report_advance 每 100 条与末条上报" {
  reset_run()
  let seen : Array[(Int, Int)] = []
  @progress.set_wildcard_sink((p, t) => seen.push((p, t)))
  @progress.begin_export("", 250, false)
  @progress.begin_batch(250)
  for _ in 0..<250 {
    @progress.report_advance()
  }
  @progress.finish_batch()
  @progress.finish_run()
  @progress.set_wildcard_sink((_, _) => ())
  // begin_batch 的 0/250、100、200、250；finish_batch 不重复上报。
  let mut has100 = false
  let mut has200 = false
  for pair in seen {
    if pair.0 == 100 {
      has100 = true
    }
    if pair.0 == 200 {
      has200 = true
    }
  }
  assert_true(has100)
  assert_true(has200)
  assert_eq(seen[seen.length() - 1].0, 250)
  let s = @progress.snapshot()
  assert_eq(s.processed, 250UL)
  assert_eq(s.phase, @abiv1.ProgressPhase::PROGRESS_PHASE_DONE)
}
