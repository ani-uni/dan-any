struct ComputeProgressBar {
  total : Int
}

fn ComputeProgressBar::new(total : Int) -> Self {
  { total, }
}

fn ComputeProgressBar::update(self : ComputeProgressBar, processed : Int) -> Unit {
  ignore(self.total)
  ignore(processed)
}



///| 导入进度监听（wasm-gc stub）。
pub fn install_import_progress() -> Unit {}
pub fn uninstall_import_progress() -> Unit {}
