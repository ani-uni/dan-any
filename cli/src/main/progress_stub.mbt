struct ComputeProgressBar {
  total : Int
}

fn ComputeProgressBar::new(total : Int) -> Self {
  { total }
}

fn ComputeProgressBar::update(self : ComputeProgressBar, processed : Int) -> Unit {
  ignore(self)
  ignore(processed)
}

fn progress_file_size(path : String) -> Int64 {
  ignore(path)
  0L
}

fn install_progress_bar(session : @stream.StreamSession, total : Int64) -> Unit {
  ignore(session)
  ignore(total)
}
