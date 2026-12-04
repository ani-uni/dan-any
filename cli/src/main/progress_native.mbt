// CLI 终端进度条：基于输入字节，节流刷新（默认 100ms）。
// MoonBit core 无 stderr 抽象，使用 println + \r 覆盖当前行；输出到 stdout
// 与帧流 hex 输出可能交错，故仅在显式 --progress 时启用。

struct ProgressBar {
  total : Int64
  mut last_ns : UInt64
  mut last_pct : Int
}

fn ProgressBar::new(total : Int64) -> Self {
  { total, last_ns: 0UL, last_pct: -1 }
}

///| 节流上报：每 100ms 或百分比变化时刷新。
fn ProgressBar::update(self : ProgressBar, read : Int64) -> Unit {
  let now_ms = @env.now()
  let pct = if self.total > 0L {
    (read * 100L / self.total).to_int()
  } else {
    -1
  }
  if self.last_ns != 0UL && now_ms - self.last_ns < 100UL && pct == self.last_pct {
    return
  }
  self.last_ns = now_ms
  self.last_pct = pct
  let mb = (read.to_double() / 1048576.0 * 100.0).round() / 100.0
  if self.total > 0L {
    let total_mb = (self.total.to_double() / 1048576.0 * 100.0).round() / 100.0
    let p = if pct > 100 { 100 } else { pct }
    let filled = p / 2
    let bar = StringBuilder()
    for i in 0..<50 {
      bar.write_char(if i < filled { '=' } else { ' ' })
    }
    println("\r[\{bar.to_string()}] \{p}% (\{mb.to_string()} / \{total_mb.to_string()} MB)")
  } else {
    println("\r[\{mb.to_string()} MB read]")
  }
}

///| native/js/wasm：取文件大小（失败为 0=未知）。
fn progress_file_size(path : String) -> Int64 {
  try @fs.file_size(path) catch { _ => 0L }
}

///| native/js/wasm：在会话上安装进度条回调。
fn install_progress_bar(session : @stream.StreamSession, total : Int64) -> Unit {
  let bar = ProgressBar::new(total)
  session.set_progress_callback((read, _total) => bar.update(read))
}

///| 批量计算进度条（按记录数，用于 export/plugin 等计算密集操作）。
pub struct ComputeProgressBar {
  total : Int
}

pub fn ComputeProgressBar::new(total : Int) -> Self {
  { total }
}

pub fn ComputeProgressBar::update(self : ComputeProgressBar, processed : Int) -> Unit {
  let pct = if self.total > 0 { processed * 100 / self.total } else { 0 }
  let p = if pct > 100 { 100 } else { pct }
  let filled = p / 2
  let bar = StringBuilder()
  for i in 0..<50 {
    bar.write_char(if i < filled { '=' } else { ' ' })
  }
  println("\r[\{bar.to_string()}] \{p}% (\{processed} / \{self.total} records)")
}
