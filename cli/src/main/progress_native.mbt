// CLI 终端进度条（按记录数，用于 export/plugin 等计算密集操作）。
pub struct ComputeProgressBar {
  total : Int
}

pub fn ComputeProgressBar::new(total : Int) -> Self {
  { total, }
}

pub fn ComputeProgressBar::update(self : ComputeProgressBar, processed : Int) -> Unit {
  let pct = if self.total > 0 { processed * 100 / self.total } else { 0 }
  let p = if pct > 100 { 100 } else { pct }
  let filled = p / 2
  let bar = StringBuilder()
  for i in 0..<50 {
    bar.write_char(if i < filled { '=' } else { ' ' })
  }
  let snap = @progress.snapshot()
  let phase = @progress.phase_label(snap.phase)
  println("\r[\{bar.to_string()}] \{p}% (\{processed} / \{self.total} records) \{phase}")
}
