/// Verify embedded watermark signatures and return a compact JSON report.
pub fn verify_watermark_lite(
  records : Array[@model.LiteRecord],
  secret : String,
  expected_resource_key : String?,
) -> String {
  let buf = Buffer(capacity=128)
  let matches = Buffer(capacity=128)
  let mut valid_count = 0U
  let mut invalid_signature_count = 0U
  for r in records {
    let decoded = @danwatermark.decode_watermark(
      r.text,
      secret,
      expected_resource_key=expected_resource_key,
    )
    if decoded.valid {
      if valid_count > 0U {
        matches.write_byte(b',')
      }
      matches.write_string_utf8("{\"record_id\":")
      @model.write_json_escaped(matches, r.id)
      matches.write_string_utf8(",\"deployment_tag\":")
      @model.write_json_escaped(matches, decoded.deployment_tag)
      matches.write_string_utf8(",\"resource_hash\":")
      @model.write_json_escaped(matches, decoded.resource_hash)
      matches.write_string_utf8(",\"resource_matched\":")
      match decoded.resource_matched {
        Some(true) => matches.write_string_utf8("true")
        Some(false) => matches.write_string_utf8("false")
        None => matches.write_string_utf8("null")
      }
      matches.write_string_utf8(",\"timestamp_minutes\":")
      @model.write_u64_ascii(matches, decoded.timestamp_minutes.to_uint64())
      matches.write_byte(b'}')
      valid_count += 1U
    } else if decoded.reason == "invalid-signature" {
      invalid_signature_count += 1U
    }
  }
  buf.write_string_utf8("{\"scanned_count\":")
  @model.write_u64_ascii(buf, records.length().to_int64().reinterpret_as_uint64())
  buf.write_string_utf8(",\"valid_count\":")
  @model.write_u64_ascii(buf, valid_count.to_uint64())
  buf.write_string_utf8(",\"invalid_signature_count\":")
  @model.write_u64_ascii(buf, invalid_signature_count.to_uint64())
  buf.write_string_utf8(",\"matches\":[")
  buf.write_bytesview(matches.to_bytes()[:])
  buf.write_string_utf8("],\"algorithm_id\":\"dan_any.plugin.watermark\",\"algorithm_version\":\"1\"}")
  @model.decode_utf8_lossy(buf.to_bytes(), 0, buf.to_bytes().length())
}

/// Strip zero-width watermark characters from all record texts.
pub fn strip_watermark_lite(
  records : Array[@model.LiteRecord],
) -> Array[@model.LiteRecord] {
  let out : Array[@model.LiteRecord] = []
  for r in records {
    let stripped = @danwatermark.strip_zero_width(r.text)
    if stripped != r.text {
      out.push({ ..r, text: stripped })
    } else {
      out.push(r)
    }
  }
  out
}
