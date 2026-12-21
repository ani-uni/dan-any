// 平台权重公式与点赞计数字段契约：各适配器各自声明本平台的默认权重公式与点赞字段，
// 由 adapters/all 汇总成总表或按单适配器按需注入给 weight-formula 插件。

///| 单平台的权重与点赞字段配置。
#derive(Eq, Debug)
pub(all) struct WeightFormulaProfile {
  platform : String
  default_formula : @v3.WeightFormulaConfig?
  like_count_specs : Array[(String, String)]
}

///| 构造标准默认权重公式配置（MAX 聚合，algorithm_id = dan_any.formula.default.<platform>）。
pub fn default_weight_formula_config(
  platform : String,
  rules : Array[@v3.WeightRule],
) -> @v3.WeightFormulaConfig {
  {
    aggregation: @v3.WEIGHT_AGG_MAX,
    rules,
    algorithm_id: "dan_any.formula.default.\{platform}",
    algorithm_version: "1",
  }
}

///| WeightFormulaProfile → PlatformWeightSpec protobuf 消息。
pub fn weight_formula_profile_to_proto(
  profile : WeightFormulaProfile,
) -> @v3.PlatformWeightSpec {
  let specs : Array[@v3.LikeCountSpec] = []
  for pair in profile.like_count_specs {
    specs.push({ payload_type: pair.0, signal_key: pair.1 })
  }
  {
    platform: profile.platform,
    default_formula: profile.default_formula,
    like_count_specs: specs,
  }
}

///| PlatformWeightSpec protobuf 消息 → WeightFormulaProfile（platform 为空返回 None）。
pub fn weight_formula_profile_from_proto(
  msg : @v3.PlatformWeightSpec,
) -> WeightFormulaProfile? {
  if msg.platform.is_empty() {
    return None
  }
  let specs : Array[(String, String)] = []
  for s in msg.like_count_specs {
    if !s.payload_type.is_empty() && !s.signal_key.is_empty() {
      specs.push((s.payload_type, s.signal_key))
    }
  }
  Some({
    platform: msg.platform,
    default_formula: msg.default_formula,
    like_count_specs: specs,
  })
}

///| 编码单平台权重配置为 PlatformWeightSpec 二进制。
pub fn encode_weight_formula_profile(profile : WeightFormulaProfile) -> Bytes {
  let msg = weight_formula_profile_to_proto(profile)
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///| 解码 PlatformWeightSpec 二进制为 WeightFormulaProfile。
pub fn decode_weight_formula_profile(bytes : Bytes) -> WeightFormulaProfile? {
  if bytes.length() == 0 {
    return None
  }
  let r : Result[@v3.PlatformWeightSpec, Error] = try {
    Ok(@v3.PlatformWeightSpec::read(@lib.BytesReader::from_bytes(bytes)))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(msg) => weight_formula_profile_from_proto(msg)
    Err(_) => None
  }
}

///| 编码多平台权重配置列表为 PlatformWeightSpecList 二进制。
pub fn encode_weight_formula_profiles(
  profiles : Array[WeightFormulaProfile],
) -> Bytes {
  let specs : Array[@v3.PlatformWeightSpec] = []
  for p in profiles {
    specs.push(weight_formula_profile_to_proto(p))
  }
  let msg : @v3.PlatformWeightSpecList = { specs, }
  let buf : @buffer.Buffer = Buffer()
  ignore(try { msg.write(buf); Ok(()) } catch { e => Err(e) })
  buf.to_bytes()
}

///| 解码 PlatformWeightSpecList 二进制为 platform → WeightFormulaProfile 映射。
pub fn decode_weight_formula_profiles(
  bytes : Bytes,
) -> Map[String, WeightFormulaProfile] {
  let out : Map[String, WeightFormulaProfile] = Map([])
  if bytes.length() == 0 {
    return out
  }
  let r : Result[@v3.PlatformWeightSpecList, Error] = try {
    Ok(@v3.PlatformWeightSpecList::read(@lib.BytesReader::from_bytes(bytes)))
  } catch {
    e => Err(e)
  }
  match r {
    Ok(list) =>
      for s in list.specs {
        match weight_formula_profile_from_proto(s) {
          Some(p) => out[p.platform] = p
          None => ()
        }
      }
    Err(_) => ()
  }
  out
}

///| 按 platform 查找已注册的权重配置。
pub fn Registry::get_weight_formula(
  self : Registry,
  platform : String,
) -> WeightFormulaProfile? {
  self.weight_formulas.get(platform)
}

///| 注册平台权重配置（同 platform 后注册覆盖先注册）。
pub fn Registry::register_weight_formula(
  self : Registry,
  platform : String,
  profile : WeightFormulaProfile,
) -> Unit {
  self.weight_formulas[platform] = profile
}

///| 当前已注册权重配置的平台列表（注册序）。
pub fn Registry::list_weight_formulas(self : Registry) -> Array[String] {
  self.weight_formulas.keys().collect()
}
