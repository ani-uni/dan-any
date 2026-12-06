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


///| 导入进度监听：PARSE 阶段由 adapter 循环逐条推进，直接按快照打印。
let import_progress_last : Ref[Int] = Ref(-1)

pub fn install_import_progress() -> Unit {
  import_progress_last.val = -1
  @progress.set_current_name("import")
  @progress.register_progress_sink("import", fn(processed, total) {
    if processed == import_progress_last.val { return }
    import_progress_last.val = processed
    let snap = @progress.snapshot()
    let pct = if total > 0 { processed * 100 / total } else { 0 }
    let p = if pct > 100 { 100 } else { pct }
    let filled = p / 2
    let bar = StringBuilder()
    for i in 0..<50 {
      bar.write_char(if i < filled { '=' } else { ' ' })
    }
    println("\r[\{bar.to_string()}] \{p}% (\{processed} / \{total} items) \{@progress.phase_label(snap.phase)}")
  })
}

pub fn uninstall_import_progress() -> Unit {
  @progress.unregister_progress_sink("import")
}
