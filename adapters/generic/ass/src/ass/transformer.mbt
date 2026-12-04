// ASS 转换器：ImportBatch → ASS 文本（含 v3/v2 raw）。

///|
pub struct AssTransformer {
  options : AssOptions
  measure : WidthMeasure?
}

///|
pub fn AssTransformer::new() -> Self {
  { options: AssOptions::default(), measure: None }
}

///|
pub fn AssTransformer::with_options(options : AssOptions) -> Self {
  { options, measure: None }
}

///|
pub fn AssTransformer::with_measure(measure : WidthMeasure) -> Self {
  { options: AssOptions::default(), measure: Some(measure) }
}

///|
pub fn AssTransformer::with_options_and_measure(
  options : AssOptions,
  measure : WidthMeasure,
) -> Self {
  { options, measure: Some(measure) }
}

///|
fn content_text(content : @v3.DanmakuContent) -> String {
  match content.body {
    @v3.DanmakuContent_Body::Text(text) => text
    @v3.DanmakuContent_Body::RichText(rich) => {
      let sb = StringBuilder()
      for block in rich.blocks {
        match block.block {
          @v3.RichTextBlock_Block::Text(text) => sb.write_string(text)
          @v3.RichTextBlock_Block::Image(_) => sb.write_string("[图片]")
          _ => ()
        }
      }
      sb.to_string()
    }
    @v3.DanmakuContent_Body::Native(_) => "[高级弹幕]"
    _ => ""
  }
}

///|
fn collect_items(batch : @v3.ImportBatch, options : AssOptions) -> Array[AssItem] {
  let items : Array[AssItem] = []
  let mut order = 0
  for record in batch.records {
    @progress.report_advance()
    let data = match record.data {
      Some(d) => d
      None => continue
    }
    let content = match data.content {
      Some(c) => c
      None => continue
    }
    let text = content_text(content)
    if text.trim().length() == 0 {
      continue
    }
    let time = match data.time {
      Some(t) => t
      None => continue
    }
    let appearance = data.appearance
    let placement = match appearance {
      Some(a) => a.placement
      None => @v3.Placement::PLACEMENT_SCROLL_RTL
    }
    let font = match appearance {
      Some(a) => a.font
      None => None
    }
    let size_px = match font {
      Some(f) =>
        match f.size_px {
          Some(v) => v
          None => options.base_font_size
        }
      None => options.base_font_size
    }
    let color_argb = match font {
      Some(f) =>
        match f.color_argb {
          Some(v) => v
          None => 0xFFFFFFFFU
        }
      None => 0xFFFFFFFFU
    }
    let opacity = match font {
      Some(f) =>
        match f.opacity {
          Some(v) => v
          None => 100U
        }
      None => 100U
    }
    let bold = match font {
      Some(f) =>
        match f.bold {
          Some(v) => v
          None => options.bold
        }
      None => options.bold
    }
    items.push({
      text,
      placement,
      size_px,
      color_argb,
      opacity,
      bold,
      position_ms: time.position_ms,
      order,
    })
    order += 1
  }
  items
}

///| 直接生成 ASS 文本（便于宿主不经 Adapter trait 调用）。
pub fn generate_ass_text(
  batch : @v3.ImportBatch,
  options : AssOptions,
  measure : WidthMeasure?,
) -> String {
  let items = collect_items(batch, options)
  let layout = layout_items(items, options, measure)
  let raw_lines = if options.include_raw {
    build_raw_lines(batch)
  } else {
    []
  }
  write_ass(layout, options, raw_lines)
}

///|
pub impl @adapter_api.DanmakuTransformer for AssTransformer with fn info(self) {
  ignore(self)
  {
    id: ASS_TRANSFORMER_ID,
    version: ASS_ADAPTER_VERSION,
    platform: ASS_PLATFORM,
    carrier: "ass",
    format_version: None,
    source: None,
  }
}

///|
pub impl @adapter_api.DanmakuTransformer for AssTransformer with fn export_bytes(self, batch) {
  let text = generate_ass_text(batch, self.options, self.measure)
  @utf8.encode(text)
}
