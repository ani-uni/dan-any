fn script_direction_lite(direction : String) -> @sc.Direction {
  match ascii_lower_trimmed(direction) {
    "simplified" | "to_simplified" | "t2s" => @sc.Direction::ToSimplified
    "traditional" | "to_traditional" | "s2t" => @sc.Direction::ToTraditional
    _ => @sc.Direction::Unspecified
  }
}

pub fn convert_script_text_lite(
  text : String,
  direction : String,
  custom_entries? : Array[(String, String)] = [],
  regional? : Bool = false,
) -> String {
  @sc.convert_text(
    text,
    script_direction_lite(direction),
    custom_entries=custom_entries,
    regional=regional,
  )
}

fn apply_script_convert_lite(
  records : Array[@model.LiteRecord],
  opts : LiteProcessOptions,
) -> (Array[@model.LiteRecord], Int) {
  let dir = script_direction_lite(opts.script_convert)
  if dir is @sc.Direction::Unspecified {
    return (records, 0)
  }
  let out : Array[@model.LiteRecord] = []
  let mut converted = 0
  for r in records {
    let text = @sc.convert_text(
      r.text,
      dir,
      custom_entries=opts.script_convert_custom,
      regional=opts.script_convert_regional,
    )
    if text != r.text {
      out.push({ ..r, text })
      converted += 1
    } else {
      out.push(r)
    }
  }
  (out, converted)
}

pub fn convert_script_lite(
  records : Array[@model.LiteRecord],
  opts_bytes : Bytes,
) -> Array[@model.LiteRecord] {
  apply_script_convert_lite(records, parse_process_options(opts_bytes)).0
}
