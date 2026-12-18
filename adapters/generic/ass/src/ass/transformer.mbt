// ASS 转换器：DanmakuBundle → ASS 文本（含 v3/v2 raw）。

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
fn resolve_size_px(record_size : UInt?, options : AssOptions) -> UInt {
  match options.font_size_mode {
    @v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_OVERRIDE => options.base_font_size
    @v3.AssFontSizeMode::ASS_FONT_SIZE_MODE_SCALE =>
      match record_size {
        Some(v) => {
          let scaled = (v.to_double() * options.base_font_size.to_double() / 25.0).round().to_int()
          if scaled < 1 {
            1U
          } else {
            scaled.reinterpret_as_uint()
          }
        }
        None => options.base_font_size
      }
    _ =>
      match record_size {
        Some(v) => v
        None => options.base_font_size
      }
  }
}

///|
/// 分片导出会话：状态由闭包捕获；跑完记录后一次性排版并写出 ASS 文本。
pub struct AssExportSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
pub fn AssExportSession::new(t : AssTransformer, batch : @v3.DanmakuBundle) -> AssExportSession raise {
  AssExportSession::new_with_state(batch, t.options, t.measure)
}

///|
pub fn AssExportSession::new_with_config(
  t : AssTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> AssExportSession raise {
  let options = AssOptions::from_bytes(config, base=t.options)
  AssExportSession::new_with_state(batch, options, t.measure)
}

///|
pub fn AssExportSession::new_with_state(
  batch : @v3.DanmakuBundle,
  options : AssOptions,
  measure : WidthMeasure?,
) -> AssExportSession raise {
  let items : Array[AssItem] = []
  let mut order = 0
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {
    let layout = layout_items(items, options, measure)
    let raw_lines = if options.include_raw {
      build_raw_lines(batch)
    } else {
      []
    }
    @utf8.encode(write_ass(layout, options, raw_lines))
  }
  let step_fn = fn(budget : Int) -> @adapter_api.ExportStep raise {
    let limit = if budget <= 0 {
      total
    } else if cursor + budget > total {
      total
    } else {
      cursor + budget
    }
    while cursor < limit {
      let record = batch.records[cursor]
      cursor = cursor + 1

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
      let record_size = match font {
        Some(f) => f.size_px
        None => None
      }
      let size_px = resolve_size_px(record_size, options)
      let color_argb = match font {
        Some(f) =>
          match f.color_argb {
            Some(v) => v
            None => 0xFFFFFFFFU
          }
        None => 0xFFFFFFFFU
      }
      let opacity = if options.override_opacity {
        clamp_opacity(options.opacity)
      } else {
        match font {
          Some(f) =>
            match f.opacity {
              Some(v) => clamp_opacity(v)
              None => clamp_opacity(options.opacity)
            }
          None => clamp_opacity(options.opacity)
        }
      }
      let bold = if options.override_bold {
        options.bold
      } else {
        match font {
          Some(f) =>
            match f.bold {
              Some(v) => v
              None => options.bold
            }
          None => options.bold
        }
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
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn AssExportSession::step(
  self : AssExportSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///| 直接生成 ASS 文本（便于宿主不经 Adapter trait 调用）。
pub fn generate_ass_text(
  batch : @v3.DanmakuBundle,
  options : AssOptions,
  measure : WidthMeasure?,
) -> String {
  let r : Result[String, Error] = try {
    let session = AssExportSession::new_with_state(batch, options, measure)
    match session.step(0) {
      @adapter_api.ExportStep::Done(bytes) => Ok(@utf8.decode(bytes[:]))
      @adapter_api.ExportStep::Running(_, _) => Ok("")
    }
  } catch {
    e => Err(e)
  }
  match r {
    Ok(text) => text
    Err(_) => ""
  }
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
  let session = AssExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub impl @adapter_api.DanmakuTransformer for AssTransformer with fn export_bytes_with_config(
  self,
  batch,
  config,
) {
  let session = AssExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
