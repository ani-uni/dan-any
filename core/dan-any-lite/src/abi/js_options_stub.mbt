pub fn js_to_process_options(_v : @scan.JsVal) -> @process.LiteProcessOptions {
  @process.LiteProcessOptions::default()
}

pub fn js_to_align_options(_v : @scan.JsVal) -> @process.LiteAlignOptions {
  @process.LiteAlignOptions::default()
}
