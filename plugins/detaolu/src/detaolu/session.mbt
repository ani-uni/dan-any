//! detaolu.run 的可分片运行：过滤 → 时间窗聚类 → 生成代表记录/关系，三段推进。

///|
pub struct DetaoluRun {
  batch : @v3.DanmakuBundle
  config : @v3.DetaoluConfig
  idp : &@identity.RecordIdProvider
  created_at_ms : UInt64?
  ctx : @processing.FilterContext
  /// 0 = 过滤；1 = 聚类；2 = 生成输出；3 = 完成
  mut stage : Int
  mut cursor : Int
  decisions : Array[@v3.FilterDecision]
  kept : Array[@v3.DanmakuRecord]
  mut dropped_count : UInt
  rule_set : RuleSet
  clusters : Array[Array[@v3.DanmakuRecord]]
  cluster_feats : Array[Array[ClusterFeat]]
  cluster_groups : Array[Int]
  reasons : Array[Array[String]]
  mut tolerance_ready : Bool
  mut order : Array[Int]
  mut order_groups : Array[Int]
  origin_platforms : Map[String, Array[String]]
  like_origins : Map[String, Array[@v3.OriginRecord]]
  blacklist_hits : Array[UInt]
  blacklist_samples : Array[Array[String]]
  out_records : Array[@v3.DanmakuRecord]
  merged_records : Array[@v3.DanmakuRecord]
  merge_groups : Array[@v3.MergeGroup]
  relations : Array[@v3.DanmakuRelation]
  weight_signals : Array[@v3.WeightSignal]
  cluster_stats : Array[@v3.DetaoluClusterStats]
  mut merged_count : UInt
  mut done : DetaoluOutcome?
}

///|
pub fn DetaoluRun::new(
  batch : @v3.DanmakuBundle,
  config : @v3.DetaoluConfig,
  idp : &@identity.RecordIdProvider,
  created_at_ms : UInt64?,
) -> DetaoluRun {
  let ctx = @processing.FilterContext::from_batch(
    batch.records,
    batch.origins,
    batch.origin_links,
    batch.weight_signals,
    @processing.WeightPolicy::new(
      config.weight_prefixes,
      @processing.WeightAggregation::Max,
    ),
    origin_metas=batch.origin_metas,
  )
  let origin_platforms = origin_platforms_by_record(batch)
  let rule_set = build_rule_set(config)
  let blacklist_count = rule_set.blacklist_rules.length()
  let blacklist_hits : Array[UInt] = Array::make(blacklist_count, 0U)
  let blacklist_samples : Array[Array[String]] = Array::makei(
    blacklist_count,
    fn(_) { ([] : Array[String]) },
  )
  let like_origins : Map[String, Array[@v3.OriginRecord]] = if config.aggregate_likes == Some(true) {
    origins_by_record(batch)
  } else {
    Map([])
  }
  {
    batch,
    config,
    idp,
    created_at_ms,
    ctx,
    stage: 0,
    cursor: 0,
    decisions: [],
    kept: [],
    dropped_count: 0U,
    rule_set,
    clusters: [],
    cluster_feats: [],
    cluster_groups: [],
    reasons: [],
    tolerance_ready: false,
    order: [],
    order_groups: [],
    origin_platforms,
    like_origins,
    blacklist_hits,
    blacklist_samples,
    out_records: [],
    merged_records: [],
    merge_groups: [],
    relations: [],
    weight_signals: batch.weight_signals.copy(),
    cluster_stats: [],
    merged_count: 0U,
    done: None,
  }
}

///|
pub fn DetaoluRun::step(
  self : DetaoluRun,
  budget : Int,
) -> DetaoluOutcome? {
  if self.stage == 0 {
    let total = self.batch.records.length()
    let stop = @rules.step_stop(self.cursor, budget, total)
    let include_decisions = self.config.include_decisions == Some(true)
    while self.cursor < stop {
      let r = self.batch.records[self.cursor]
      self.cursor = self.cursor + 1
      @progress.report_advance()
      let text = text_of(r)
      let weight_value : Double = match self.ctx.weight_by_record.get(r.id) {
        Some(w) => w.value
        None => 0.0
      }
      let low_weight = self.config.min_weight > 0.0 && weight_value < self.config.min_weight
      let blacklist_idx = match_blacklist_rule(text, self.rule_set.blacklist)
      if blacklist_idx >= 0 {
        self.blacklist_hits[blacklist_idx] = self.blacklist_hits[blacklist_idx] + 1U
        let sample_limit = self.config.blacklist_sample_limit.unwrap_or(5U).reinterpret_as_int()
        if self.blacklist_samples[blacklist_idx].length() < sample_limit {
          self.blacklist_samples[blacklist_idx].push(text)
        }
        self.dropped_count += 1U
        if include_decisions {
          self.decisions.push(@v3.FilterDecision::{
            record_id: r.id,
            kept: false,
            rule_id: Some("blacklist"),
            reason: Some("hit blacklist"),
          })
        }
      } else if low_weight {
        self.dropped_count += 1U
        if include_decisions {
          self.decisions.push(@v3.FilterDecision::{
            record_id: r.id,
            kept: false,
            rule_id: Some("min_weight"),
            reason: Some("weight below threshold"),
          })
        }
      } else {
        self.kept.push(r)
        if include_decisions {
          self.decisions.push(@v3.FilterDecision::{
            record_id: r.id,
            kept: true,
            rule_id: None,
            reason: None,
          })
        }
      }
    }
    if self.cursor < total {
      return None
    }
    self.stage = 1
    self.cursor = 0
  }
  if self.stage == 1 {
    if !self.tolerance_ready {
      self.tolerance_ready = true
      let n = self.kept.length()
      if tolerance_mode_active(self.config) {
        let positions : Array[UInt] = Array(capacity=n)
        for r in self.kept { positions.push(position_of(r)) }
        let (order, groups) = tolerance_plan(
          positions,
          self.config.time_point_tolerance_ms.unwrap_or(0U),
        )
        self.order = order
        self.order_groups = groups
      } else {
        self.order = Array::makei(n, fn(i) { i })
        self.order_groups = Array::make(n, 0)
      }
    }
    let total = self.order.length()
    let stop = @rules.step_stop(self.cursor, budget, total)
    let tolerance_mode = tolerance_mode_active(self.config)
    let bucket_ms = effective_bucket_ms(self.config)
    while self.cursor < stop {
      let k = self.cursor
      let idx = self.order[k]
      self.cursor = self.cursor + 1
      @progress.report_advance()
      let r = self.kept[idx]
      let fr = make_cluster_feat(r, self.config, self.rule_set)
      let whitelist_hit = self.config.keep_whitelist_untouched &&
        rule_matches(text_of(r), self.rule_set.whitelist)
      if tolerance_mode {
        cluster_insert(
          self.clusters, self.cluster_feats, self.cluster_groups,
          self.reasons, r, fr, whitelist_hit, self.config, 0U, true,
          self.order_groups[k],
        )
      } else {
        cluster_insert(
          self.clusters, self.cluster_feats, self.cluster_groups,
          self.reasons, r, fr, whitelist_hit, self.config, bucket_ms, false, 0,
        )
      }
    }
    if self.cursor < total {
      return None
    }
    self.stage = 2
    self.cursor = 0
  }
  if self.stage == 2 {
    let total = self.clusters.length()
    let stop = @rules.step_stop(self.cursor, budget, total)
    let algo_id = if self.config.non_strict { ALGO_ID_NON_STRICT } else { ALGO_ID }
    while self.cursor < stop {
      let ci = self.cursor
      self.cursor = self.cursor + 1
      @progress.report_advance()
      let group = self.clusters[ci]
      if group.length() == 1 {
        self.out_records.push(group[0])
        continue
      }
      let chosen = most_common_text(group)
      let base_data = group[0].data.unwrap()
      let display_text = merged_display_text(
        group,
        chosen,
        self.config,
        self.origin_platforms,
      )
      let mut tags : Array[@v3.Tag] = []
      match base_data.classification {
        Some(c) => tags = c.tags.copy()
        None => ()
      }
      if !tags.contains(@v3.Tag::TAG_PROTECTED) {
        tags.push(@v3.Tag::TAG_PROTECTED)
      }
      let content : @v3.DanmakuContent = @v3.DanmakuContent::{
        body: @v3.DanmakuContent_Body::Text(display_text),
      }
      let appearance = representative_appearance(group, self.config)
      let data : @v3.Danmaku = {
        time: base_data.time,
        author: Some({ id: Some({ domain: BOT_DOMAIN, id: BOT_ID }) }),
        classification: Some({ tags, }),
        appearance,
        content: Some(content),
        send_time: base_data.send_time,
      }
      let digest = @digest.semantic_digest(data)
      let merged_id = self.idp.new_record_id()
      let record : @v3.DanmakuRecord = {
        id: merged_id,
        data: Some(data),
        content_digest: Some(digest),
      }
      self.out_records.push(record)
      self.merged_records.push(record)
      self.merged_count += 1U
      if self.config.aggregate_likes == Some(true) {
        let sum = cluster_like_sum(
          group,
          self.batch.weight_signals,
          self.batch.origin_metas,
          self.like_origins,
        )
        append_like_signals(
          self.weight_signals,
          merged_id,
          sum,
          self.created_at_ms,
        )
      }
      let member_ids : Array[String] = []
      let senders : Array[String] = []
      for m in group {
        member_ids.push(m.id)
        let s = sender_of(m)
        if s != "" && !senders.contains(s) {
          senders.push(s)
        }
      }
      let duration = @rules.cluster_duration_ms(
        position_of(group[0]),
        position_of(group[group.length() - 1]),
      )
      self.merge_groups.push(@v3.MergeGroup::{
        merged_record_id: merged_id,
        member_ids,
        senders,
        member_count: group.length().reinterpret_as_uint(),
        duration_ms: duration,
        algorithm_id: algo_id,
        algorithm_version: ALGO_VERSION,
      })
      for m in group {
        self.relations.push(
          @processing.make_relation(
            merged_id,
            m.id,
            @v3.RELATION_DERIVED,
            algo_id,
            ALGO_VERSION,
            Some(1.0),
            self.created_at_ms,
          ),
        )
      }
      self.cluster_stats.push(@v3.DetaoluClusterStats::{
        member_count: group.length().reinterpret_as_uint(),
        duration_ms: duration,
        member_ids,
        senders,
        max_similarity: 1.0,
        representative_text: chosen,
        similarity_reasons: self.reasons[ci],
      })
    }
    if self.cursor < total {
      return None
    }
    self.stage = 3
  }
  let algo_id = if self.config.non_strict { ALGO_ID_NON_STRICT } else { ALGO_ID }
  let out_batch : @v3.DanmakuBundle = {
    ..self.batch,
    records: self.out_records,
    merge_groups: self.merge_groups,
    relations: self.relations,
    weight_signals: self.weight_signals,
  }
  let report : @v3.DetaoluReport = @v3.DetaoluReport::{
    algorithm_id: algo_id,
    algorithm_version: ALGO_VERSION,
    input_count: self.batch.records.length().reinterpret_as_uint(),
    kept_count: (self.batch.records.length() - self.dropped_count.reinterpret_as_int()).reinterpret_as_uint(),
    dropped_count: self.dropped_count,
    merged_count: self.merged_count,
    clusters: self.cluster_stats,
    filter_decisions: self.decisions,
    blacklist_stats: build_blacklist_stats(
      self.rule_set.blacklist_rules,
      self.blacklist_hits,
      self.blacklist_samples,
    ),
    invalid_patterns: self.rule_set.invalid,
  }
  let outcome : DetaoluOutcome = { batch: out_batch, report }
  self.done = Some(outcome)
  Some(outcome)
}

///|
pub struct DetaoluPluginSession {
  step_fn : (Int) -> @adapter_api.ExportStep raise
}

///|
fn session_response(bundle : Bytes, report : Bytes) -> @v3.PluginResponse {
  {
    ..Default::default(),
    status: @v3.PluginStatus::PLUGIN_STATUS_OK,
    output_bundle: bundle,
    report,
  }
}

///|
pub fn DetaoluPluginSession::new(req : @v3.PluginRequest) -> DetaoluPluginSession raise {
  if req.plugin_id != DETAOLU_PLUGIN_ID {
    let resp = response_error(
      @v3.PluginStatus::PLUGIN_STATUS_UNKNOWN_PLUGIN,
      "unknown plugin_id: \{req.plugin_id}",
    )
    let bytes = match encode_message(resp) {
      Some(v) => v
      None => empty_bytes()
    }
    return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
  }
  let batch = try @v3.DanmakuBundle::read(@lib.BytesReader::from_bytes(req.payload)) catch {
    _ => {
      let resp = response_error(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "batch decode failed")
      let bytes = match encode_message(resp) {
        Some(v) => v
        None => empty_bytes()
      }
      return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
    }
  }
  let config = if req.config.length() == 0 {
    @v3.DetaoluConfig::default()
  } else {
    try @v3.DetaoluConfig::read(@lib.BytesReader::from_bytes(req.config)) catch {
      _ => {
        let resp = response_error(@v3.PluginStatus::PLUGIN_STATUS_BAD_INPUT, "config decode failed")
        let bytes = match encode_message(resp) {
          Some(v) => v
          None => empty_bytes()
        }
        return { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
      }
    }
  }
  if req.method_ == "run" {
    let idp = @identity.DeterministicRecordIdProvider::new(seed_of(req.created_at_ms))
    let run = DetaoluRun::new(batch, config, idp, opt_created_at(req.created_at_ms))
    // 三段（过滤/聚类/生成）按记录处理次数计进度。
    @progress.set_records_total(batch.records.length() * 3)
    {
      step_fn: fn(budget) {
        match run.step(budget) {
          None => @adapter_api.ExportStep::Running(run.cursor, run.batch.records.length() * 3)
          Some(outcome) => {
            let out_batch = match encode_message(outcome.batch) {
              Some(v) => v
              None => empty_bytes()
            }
            let report = match encode_message(outcome.report) {
              Some(v) => v
              None => empty_bytes()
            }
            @adapter_api.ExportStep::Done(
              match encode_message(session_response(out_batch, report)) {
                Some(v) => v
                None => empty_bytes()
              },
            )
          }
        }
      },
    }
  } else if req.method_ == "similar" {
    let run = SimilarRun::new(batch, opt_created_at(req.created_at_ms))
    @progress.set_records_total(batch.records.length())
    {
      step_fn: fn(budget) {
        match run.step(budget) {
          None => @adapter_api.ExportStep::Running(run.cursor, run.n)
          Some(out) => {
            let bytes = match encode_message(out) {
              Some(v) => v
              None => empty_bytes()
            }
            @adapter_api.ExportStep::Done(
              match encode_message(session_response(bytes, empty_bytes())) {
                Some(v) => v
                None => empty_bytes()
              },
            )
          }
        }
      },
    }
  } else {
    let bytes = match encode_message(run_plugin(req)) {
      Some(v) => v
      None => empty_bytes()
    }
    { step_fn: fn(_budget) { @adapter_api.ExportStep::Done(bytes) } }
  }
}

///|
pub fn DetaoluPluginSession::step(
  self : DetaoluPluginSession,
  budget : Int,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub struct SimilarRun {
  batch : @v3.DanmakuBundle
  created_at : UInt64?
  relations : Array[@v3.DanmakuRelation]
  n : Int
  mut cursor : Int
  mut done : @v3.DanmakuBundle?
}

///|
pub fn SimilarRun::new(batch : @v3.DanmakuBundle, created_at : UInt64?) -> SimilarRun {
  {
    batch,
    created_at,
    relations: batch.relations.copy(),
    n: batch.records.length(),
    cursor: 0,
    done: None,
  }
}

///|
pub fn SimilarRun::step(self : SimilarRun, budget : Int) -> @v3.DanmakuBundle? {
  let limit = @rules.step_stop(self.cursor, budget, self.n)
  while self.cursor < limit {
    let i = self.cursor
    self.cursor = self.cursor + 1
    @progress.report_advance()
    let ri = self.batch.records[i]
    let ti = text_of(ri)
    if ti.is_empty() {
      continue
    }
    let pi = position_of(ri).to_int64()
    let ai = sender_of(ri)
    let mut j = i + 1
    while j < self.n {
      let rj = self.batch.records[j]
      if text_of(rj) == ti {
        let diff = (pi - position_of(rj).to_int64()).abs()
        if diff < SIMILAR_WINDOW_MS {
          let time_score = 1.0 - diff.to_double() / SIMILAR_WINDOW_MS.to_double()
          let author_score = if ai != "" && ai == sender_of(rj) { 1.0 } else { 0.0 }
          let score = 0.6 + 0.25 * time_score + 0.15 * author_score
          if score >= SIMILAR_THRESHOLD && score > 0.0 {
            let (src, tgt) = if ri.id <= rj.id { (ri.id, rj.id) } else { (rj.id, ri.id) }
            @processing.add_relation(
              self.relations,
              @processing.make_relation(
                src,
                tgt,
                @v3.RELATION_SIMILAR,
                SIMILAR_ALGO_ID,
                ALGO_VERSION,
                Some(score),
                self.created_at,
              ),
            )
            |> ignore
          }
        }
      }
      j += 1
    }
  }
  if self.cursor < self.n {
    return None
  }
  let out : @v3.DanmakuBundle = { ..self.batch, relations: self.relations }
  self.done = Some(out)
  Some(out)
}
