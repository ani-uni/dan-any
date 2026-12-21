//! field_stats 的可分片运行（从批量实现机械生成，语义逐条对应）。

///|
pub struct FieldStatsRun {
  placement_counts : Map[UInt, UInt]
  color_counts : Map[UInt, UInt]
  size_counts : Map[UInt, UInt]
  tag_counts : Map[UInt, UInt]
  author_counts : Map[String, (String, String, UInt)]
  platform_counts : Map[String, UInt]
  platform_by_record : Map[String, String]
  mut missing_appearance : UInt
  mut missing_color : UInt
  mut missing_size : UInt
  mut untagged : UInt
  mut missing_author : UInt
  mut missing_platform : UInt
  top_n : UInt
  min_count : UInt
  filtered_out_count : UInt
  records : Array[@v3.DanmakuRecord]
  batch : @v3.DanmakuBundle
  mut cursor : Int
  mut done : @v3.FieldStatsReport?
}

///|
pub fn FieldStatsRun::new(
  batch : @v3.DanmakuBundle,
  config : @v3.FieldStatsConfig,
) -> Result[FieldStatsRun, String] {

  let top_n = match positive_or_default(config.top_n, DEFAULT_TOP_N, "INVALID_TOP_N") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let min_count = match positive_or_default(
    config.min_count,
    DEFAULT_MIN_COUNT,
    "INVALID_MIN_COUNT",
  ) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let origin_by_id : Map[String, @v3.OriginRecord] = Map([])
  for origin in batch.origins {
    origin_by_id[origin.id] = origin
  }
  let platform_by_record : Map[String, String] = Map([])
  for link in batch.origin_links {
    if !platform_by_record.contains(link.record_id) {
      for attachment in link.origins {
        match origin_by_id.get(attachment.origin_id) {
          Some(origin) => {
            let p = @json_ext.origin_platform(batch.origin_metas, origin)
            if !p.is_empty() {
              platform_by_record[link.record_id] = p
              break
            }
          }
          None => ()
        }
      }
    }
  }
  match validate_filter(filter_or_default(config.filter)) {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  let (records, filtered_out_count) = filter_records(
    batch.records,
    filter_or_default(config.filter),
  )
  Ok({
    placement_counts: Map([]),
    color_counts: Map([]),
    size_counts: Map([]),
    tag_counts: Map([]),
    author_counts: Map([]),
    platform_counts: Map([]),
    platform_by_record,
    missing_appearance: 0U,
    missing_color: 0U,
    missing_size: 0U,
    untagged: 0U,
    missing_author: 0U,
    missing_platform: 0U,
    top_n,
    min_count,
    filtered_out_count,
    records,
    batch,
    cursor: 0,
    done: None,
  })
}

///|
pub fn FieldStatsRun::step(
  self : FieldStatsRun,
  budget : Int,
) -> Result[@v3.FieldStatsReport?, String] {
  let total = self.records.length()
  let limit = if budget <= 0 {
    total
  } else if self.cursor + budget > total {
    total
  } else {
    self.cursor + budget
  }
  while self.cursor < limit {
    let record = self.records[self.cursor]
    self.cursor = self.cursor + 1
    @progress.report_advance()

    match record.data {
      Some(data) => {
        match data.appearance {
          Some(appearance) => {
            let placement_code = appearance.placement.to_enum().0
            match self.placement_counts.get(placement_code) {
              Some(count) => self.placement_counts[placement_code] = count + 1U
              None => self.placement_counts[placement_code] = 1U
            }
            match appearance.font {
              Some(font) => {
                match font.color_argb {
                  Some(color) =>
                    match self.color_counts.get(color) {
                      Some(count) => self.color_counts[color] = count + 1U
                      None => self.color_counts[color] = 1U
                    }
                  None => self.missing_color += 1U
                }
                match font.size_px {
                  Some(size) =>
                    match self.size_counts.get(size) {
                      Some(count) => self.size_counts[size] = count + 1U
                      None => self.size_counts[size] = 1U
                    }
                  None => self.missing_size += 1U
                }
              }
              None => {
                self.missing_color += 1U
                self.missing_size += 1U
              }
            }
          }
          None => {
            self.missing_appearance += 1U
            self.missing_color += 1U
            self.missing_size += 1U
          }
        }
        match data.classification {
          Some(classification) =>
            if classification.tags.length() > 0 {
              for tag in classification.tags {
                let tag_code = tag.to_enum().0
                match self.tag_counts.get(tag_code) {
                  Some(count) => self.tag_counts[tag_code] = count + 1U
                  None => self.tag_counts[tag_code] = 1U
                }
              }
            } else {
              self.untagged += 1U
            }
          None => self.untagged += 1U
        }
        match data.author {
          Some(author) =>
            match author.id {
              Some(id) => {
                let key = "\{id.domain.length()}:\{id.domain}\{id.id.length()}:\{id.id}"
                match self.author_counts.get(key) {
                  Some((domain, author_id, count)) =>
                    self.author_counts[key] = (domain, author_id, count + 1U)
                  None => self.author_counts[key] = (id.domain, id.id, 1U)
                }
              }
              None => self.missing_author += 1U
            }
          None => self.missing_author += 1U
        }
      }
      None => {
        self.missing_appearance += 1U
        self.missing_color += 1U
        self.missing_size += 1U
        self.untagged += 1U
        self.missing_author += 1U
      }
    }
    match self.platform_by_record.get(record.id) {
      Some(platform) =>
        match self.platform_counts.get(platform) {
          Some(count) => self.platform_counts[platform] = count + 1U
          None => self.platform_counts[platform] = 1U
        }
      None => self.missing_platform += 1U
    }
  }
  if self.cursor < total {
    return Ok(None)
  }
  if self.done is None {

  let placement_items : Array[(@v3.Placement, UInt, UInt)] = []
  let mut placement_index = 0U
  for (code, count) in self.placement_counts {
    placement_items.push((@v3.Placement::from_enum(@lib.Enum(code)), count, placement_index))
    placement_index += 1U
  }
  let placements : Array[@v3.PlacementCount] = []
  for item in top_items(placement_items, self.top_n, self.min_count) {
    placements.push({ placement: item.0, count: item.1 })
  }
  let color_items : Array[(UInt, UInt, UInt)] = []
  let mut color_index = 0U
  for (color, count) in self.color_counts {
    color_items.push((color, count, color_index))
    color_index += 1U
  }
  let colors : Array[@v3.ColorCount] = []
  for item in top_items(color_items, self.top_n, self.min_count) {
    colors.push({ color_argb: item.0, count: item.1 })
  }
  let size_items : Array[(UInt, UInt, UInt)] = []
  let mut size_index = 0U
  for (size, count) in self.size_counts {
    size_items.push((size, count, size_index))
    size_index += 1U
  }
  let font_sizes : Array[@v3.SizeCount] = []
  for item in top_items(size_items, self.top_n, self.min_count) {
    font_sizes.push({ size_px: item.0, count: item.1 })
  }
  let tag_items : Array[(@v3.Tag, UInt, UInt)] = []
  let mut tag_index = 0U
  for (code, count) in self.tag_counts {
    tag_items.push((@v3.Tag::from_enum(@lib.Enum(code)), count, tag_index))
    tag_index += 1U
  }
  let tags : Array[@v3.TagCount] = []
  for item in top_items(tag_items, self.top_n, self.min_count) {
    tags.push({ tag: item.0, count: item.1 })
  }
  let author_items : Array[((String, String), UInt, UInt)] = []
  let mut author_index = 0U
  for (_, value) in self.author_counts {
    author_items.push(((value.0, value.1), value.2, author_index))
    author_index += 1U
  }
  let authors : Array[@v3.AuthorCount] = []
  for item in top_items(author_items, self.top_n, self.min_count) {
    authors.push({ domain: item.0.0, id: item.0.1, count: item.1 })
  }
  let platform_items : Array[(String, UInt, UInt)] = []
  let mut platform_index = 0U
  for (platform, count) in self.platform_counts {
    platform_items.push((platform, count, platform_index))
    platform_index += 1U
  }
  let platforms : Array[@v3.PlatformCount] = []
  for item in top_items(platform_items, self.top_n, self.min_count) {
    platforms.push({ platform: item.0, count: item.1 })
  }
    let report : @v3.FieldStatsReport = {
    placements,
    colors,
    font_sizes,
    tags,
    authors,
    platforms,
    input_count: self.batch.records.length().reinterpret_as_uint(),
    missing_appearance_count: self.missing_appearance,
    missing_color_count: self.missing_color,
    missing_size_count: self.missing_size,
    untagged_record_count: self.untagged,
    missing_author_count: self.missing_author,
    missing_platform_count: self.missing_platform,
    distinct_placement_count: self.placement_counts.length().reinterpret_as_uint(),
    distinct_color_count: self.color_counts.length().reinterpret_as_uint(),
    distinct_size_count: self.size_counts.length().reinterpret_as_uint(),
    distinct_tag_count: self.tag_counts.length().reinterpret_as_uint(),
    distinct_author_count: self.author_counts.length().reinterpret_as_uint(),
    distinct_platform_count: self.platform_counts.length().reinterpret_as_uint(),
    top_n: self.top_n,
    min_count: self.min_count,
    algorithm_id: FIELD_STATS_ALGO_ID,
    algorithm_version: FIELD_STATS_ALGO_VERSION,
    filtered_out_count: self.filtered_out_count,
  }
    self.done = Some(report)
  }
  Ok(self.done)
}
