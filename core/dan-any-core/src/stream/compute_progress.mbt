// 批量计算进度（导出 / detaolu / analytics）。
// 这些操作都以「遍历 N 条记录」为单位；进度 = processed / total。
// 与输入字节进度不同：批量计算无法按字节流式推进，只能按记录报告。

///| 批量进度快照。
pub(all) struct ComputeProgress {
  processed : Int
  total : Int
}

pub fn ComputeProgress::ratio(self : ComputeProgress) -> Double {
  if self.total <= 0 {
    0.0
  } else {
    let p = if self.processed > self.total { self.total } else { self.processed }
    p.to_double() / self.total.to_double()
  }
}

///| 批量进度累加器：每处理一条记录调用 advance，回调可节流。
pub struct ComputeProgressTracker {
  total : Int
  mut processed : Int
  callback : ((ComputeProgress) -> Unit)?
}

pub fn ComputeProgressTracker::new(total : Int, callback : ((ComputeProgress) -> Unit)?) -> Self {
  { total, processed: 0, callback }
}

pub fn ComputeProgressTracker::advance(self : ComputeProgressTracker, count : Int) -> Unit {
  self.processed += count
  match self.callback {
    Some(cb) => cb(ComputeProgress::{ processed: self.processed, total: self.total })
    None => ()
  }
}

pub fn ComputeProgressTracker::snapshot(self : ComputeProgressTracker) -> ComputeProgress {
  { processed: self.processed, total: self.total }
}
