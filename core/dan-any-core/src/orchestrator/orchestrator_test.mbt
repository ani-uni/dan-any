test "schedule preserves index order" {
  let jobs = [Job::{ index: 2, payload: () }, Job::{ index: 0, payload: () }, Job::{ index: 1, payload: () }]
  let executor : Executor[Unit] = { run: fn(job) { JobResult::ok(job.index, b"x") } }
  let results = schedule(jobs, executor, 2)
  let sorted = sort_by_index(results)
  assert_eq(sorted[0].index, 0)
  assert_eq(sorted[1].index, 1)
  assert_eq(sorted[2].index, 2)
}

test "failed job isolated" {
  let jobs = [Job::{ index: 0, payload: () }, Job::{ index: 1, payload: () }]
  let executor : Executor[Unit] = { run: fn(job) {
    if job.index == 0 { JobResult::fail(0, "boom") } else { JobResult::ok(1, b"ok") }
  } }
  let results = sort_by_index(schedule(jobs, executor, 2))
  assert_true(results[0].error is Some(_))
  assert_true(results[1].error is None)
  let out = concat_outputs(results)
  assert_eq(out, b"ok")
}
