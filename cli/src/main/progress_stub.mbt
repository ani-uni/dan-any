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

