// 过滤器（计划 §6.5 P4）：可组合、可报告；过滤不等于物理删除。
// apply_filter 返回保留子集 + FilterReport（逐条决策），输入记录不被修改。

///|
const FILTER_ALGO_ID : String = "dan_any.processing.filter"

///|
const FILTER_ALGO_VERSION : String = "1"

///|
/// 过滤判定：Keep 或 Drop（带命中规则与原因，供报告）
#derive(Eq, Debug)
pub(all) enum FilterVerdict {
  Keep
  Drop(String, String)
}

///|
/// 过滤上下文：平台与有效权重（由 batch 构建）
#derive(Eq)
pub(all) struct FilterContext {
  platform_by_record : Map[String, String]
  weight_by_record : Map[String, EffectiveWeight]
}

///|
pub fn FilterContext::new() -> Self {
  { platform_by_record: Map([]), weight_by_record: Map([]), }
}

///|
/// 从批数据构建上下文（平台取首个关联来源；权重按策略决议）
pub fn FilterContext::from_batch(
  records : Array[@v3.DanmakuRecord],
  origins : Array[@v3.OriginRecord],
  origin_links : Array[@v3.OriginLink],
  signals : Array[@v3.WeightSignal],
  policy : WeightPolicy,
  origin_metas~ : Array[@v3.OriginMeta] = [],
) -> Self {
  let by_id : Map[String, @v3.OriginRecord] = Map([])
  for o in origins {
    by_id[o.id] = o
  }
  let ctx = FilterContext::new()
  for link in origin_links {
    for att in link.origins {
      match by_id.get(att.origin_id) {
        Some(o) =>
          if !ctx.platform_by_record.contains(link.record_id) {
            ctx.platform_by_record[link.record_id] = @json_ext.origin_platform(
              origin_metas,
              o,
            )
          }
        None => ()
      }
    }
  }
  for r in records {
    match resolve_weight(r.id, signals, policy) {
      Some(w) => ctx.weight_by_record[r.id] = w
      None => ()
    }
  }
  ctx
}

///|
/// 过滤器接口
pub(open) trait Filter {
  fn id(self : Self) -> String
  fn evaluate(self : Self, record : @v3.DanmakuRecord, ctx : FilterContext) -> FilterVerdict
}

///|
/// 过滤结果：保留子集 + 报告
#derive(Eq, Debug)
pub(all) struct FilterOutcome {
  kept : Array[@v3.DanmakuRecord]
  report : @v3.FilterReport
}

///|
/// 标签过滤：keep_when_present=true 保留含该 tag 的记录
#derive(Eq, Debug)
pub(all) struct TagFilter {
  tag : @v3.Tag
  keep_when_present : Bool
}

///|
pub fn TagFilter::new(tag : @v3.Tag, keep_when_present : Bool) -> Self {
  { tag, keep_when_present, }
}

///|
pub impl Filter for TagFilter with fn id(self) {
  let mode = if self.keep_when_present { "present" } else { "absent" }
  "dan_any.filter.tag[\{self.tag.to_enum().0}]:\{mode}"
}

///|
pub impl Filter for TagFilter with fn evaluate(self, record, ctx) {
  ignore(ctx)
  let has = match record.data {
    Some(d) =>
      match d.classification {
        Some(c) => c.tags.contains(self.tag)
        None => false
      }
    None => false
  }
  if has == self.keep_when_present {
    Keep
  } else {
    let want = if self.keep_when_present { "包含" } else { "不包含" }
    Drop(Filter::id(self), "tag \{want} \{self.tag.to_enum().0}")
  }
}

///|
/// 时间范围过滤（position_ms 闭区间；None 表示不限）
#derive(Eq, Debug)
pub(all) struct TimeRangeFilter {
  min_ms : UInt32?
  max_ms : UInt32?
}

///|
pub fn TimeRangeFilter::new(min_ms : UInt32?, max_ms : UInt32?) -> Self {
  { min_ms, max_ms, }
}

///|
pub impl Filter for TimeRangeFilter with fn id(self) {
  ignore(self)
  "dan_any.filter.time_range"
}

///|
pub impl Filter for TimeRangeFilter with fn evaluate(self, record, ctx) {
  ignore(ctx)
  let pos = match record.data {
    Some(d) =>
      match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
    None => 0U
  }
  let too_early = match self.min_ms {
    Some(m) => pos < m
    None => false
  }
  let too_late = match self.max_ms {
    Some(m) => pos > m
    None => false
  }
  if too_early || too_late {
    Drop(Filter::id(self), "position \{pos} 不在范围内")
  } else {
    Keep
  }
}

///|
/// 作者过滤（domain/id 均可选；未指定的维度不约束）
#derive(Eq, Debug)
pub(all) struct AuthorFilter {
  domain : String?
  id : String?
}

///|
pub fn AuthorFilter::new(domain : String?, id : String?) -> Self {
  { domain, id, }
}

///|
pub impl Filter for AuthorFilter with fn id(self) {
  ignore(self)
  "dan_any.filter.author"
}

///|
pub impl Filter for AuthorFilter with fn evaluate(self, record, ctx) {
  ignore(ctx)
  let (d, i) = match record.data {
    Some(data) =>
      match data.author {
        Some(a) =>
          match a.id {
            Some(id) => (Some(id.domain), Some(id.id))
            None => (None, None)
          }
        None => (None, None)
      }
    None => (None, None)
  }
  let domain_ok = match self.domain {
    Some(want) => d == Some(want)
    None => true
  }
  let id_ok = match self.id {
    Some(want) => i == Some(want)
    None => true
  }
  if domain_ok && id_ok {
    Keep
  } else {
    Drop(Filter::id(self), "作者不匹配")
  }
}

///|
/// 文本包含过滤（仅文本内容参与；非文本视为不匹配）
#derive(Eq, Debug)
pub(all) struct TextContainsFilter {
  needle : String
}

///|
pub fn TextContainsFilter::new(needle : String) -> Self {
  { needle, }
}

///|
pub impl Filter for TextContainsFilter with fn id(self) {
  ignore(self)
  "dan_any.filter.text_contains"
}

///|
pub impl Filter for TextContainsFilter with fn evaluate(self, record, ctx) {
  ignore(ctx)
  let hit = match record.data {
    Some(d) =>
      match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Text(t) => t.contains(self.needle)
            _ => false
          }
        None => false
      }
    None => false
  }
  if hit {
    Keep
  } else {
    Drop(Filter::id(self), "文本不包含 \"\{self.needle}\"")
  }
}

///|
/// 来源平台过滤
#derive(Eq, Debug)
pub(all) struct PlatformFilter {
  platform : String
}

///|
pub fn PlatformFilter::new(platform : String) -> Self {
  { platform, }
}

///|
pub impl Filter for PlatformFilter with fn id(self) {
  ignore(self)
  "dan_any.filter.platform"
}

///|
pub impl Filter for PlatformFilter with fn evaluate(self, record, ctx) {
  match ctx.platform_by_record.get(record.id) {
    Some(p) =>
      if p == self.platform {
        Keep
      } else {
        Drop(Filter::id(self), "平台 \{p} != \{self.platform}")
      }
    None => Drop(Filter::id(self), "无来源平台信息")
  }
}

///|
/// 有效权重下限过滤（无权重视为不满足）
#derive(Eq, Debug)
pub(all) struct WeightAtLeastFilter {
  min_value : Double
}

///|
pub fn WeightAtLeastFilter::new(min_value : Double) -> Self {
  { min_value, }
}

///|
pub impl Filter for WeightAtLeastFilter with fn id(self) {
  ignore(self)
  "dan_any.filter.weight_at_least"
}

///|
pub impl Filter for WeightAtLeastFilter with fn evaluate(self, record, ctx) {
  match ctx.weight_by_record.get(record.id) {
    Some(w) =>
      if w.value >= self.min_value {
        Keep
      } else {
        Drop(Filter::id(self), "权重 \{w.value} < \{self.min_value}")
      }
    None => Drop(Filter::id(self), "无有效权重")
  }
}

///|
/// 组合：全部满足才保留（报告首个失败规则）
pub(all) struct AllFilter {
  filters : Array[&Filter]
}

///|
pub fn AllFilter::new(filters : Array[&Filter]) -> Self {
  { filters, }
}

///|
pub impl Filter for AllFilter with fn id(self) {
  ignore(self)
  "dan_any.filter.all"
}

///|
pub impl Filter for AllFilter with fn evaluate(self, record, ctx) {
  for f in self.filters {
    match f.evaluate(record, ctx) {
      Keep => ()
      Drop(rule, reason) => return Drop(rule, reason)
    }
  }
  Keep
}

///|
/// 组合：任一满足即保留（全部失败时报告首个失败规则）
pub(all) struct AnyFilter {
  filters : Array[&Filter]
}

///|
pub fn AnyFilter::new(filters : Array[&Filter]) -> Self {
  { filters, }
}

///|
pub impl Filter for AnyFilter with fn id(self) {
  ignore(self)
  "dan_any.filter.any"
}

///|
pub impl Filter for AnyFilter with fn evaluate(self, record, ctx) {
  let mut first_drop : (String, String)? = None
  for f in self.filters {
    match f.evaluate(record, ctx) {
      Keep => return Keep
      Drop(rule, reason) =>
        match first_drop {
          None => first_drop = Some((rule, reason))
          Some(_) => ()
        }
    }
  }
  match first_drop {
    Some((rule, reason)) => Drop(rule, reason)
    None => Drop(Filter::id(self), "无子规则")
  }
}

///|
/// 组合：取反
pub(all) struct NotFilter {
  filter : &Filter
}

///|
pub fn NotFilter::new(filter : &Filter) -> Self {
  { filter, }
}

///|
pub impl Filter for NotFilter with fn id(self) {
  ignore(self)
  "dan_any.filter.not"
}

///|
pub impl Filter for NotFilter with fn evaluate(self, record, ctx) {
  match self.filter.evaluate(record, ctx) {
    Keep => Drop(Filter::id(self), "被 Not 规则排除")
    Drop(_, _) => Keep
  }
}

///|
/// 执行过滤：返回保留子集与逐条报告；输入不被修改
pub fn apply_filter(
  records : Array[@v3.DanmakuRecord],
  filter : &Filter,
  ctx : FilterContext,
) -> FilterOutcome {
  let kept : Array[@v3.DanmakuRecord] = []
  let decisions : Array[@v3.FilterDecision] = []
  for r in records {
    match filter.evaluate(r, ctx) {
      Keep => {
        kept.push(r)
        decisions.push({
          record_id: r.id,
          kept: true,
          rule_id: None,
          reason: None,
        })
      }
      Drop(rule, reason) =>
        decisions.push({
          record_id: r.id,
          kept: false,
          rule_id: Some(rule),
          reason: Some(reason),
        })
    }
  }
  {
    kept,
    report: {
      decisions,
      algorithm_id: FILTER_ALGO_ID,
      algorithm_version: FILTER_ALGO_VERSION,
      kept_count: kept.length().reinterpret_as_uint(),
      dropped_count: (records.length() - kept.length()).reinterpret_as_uint(),
    },
  }
}
