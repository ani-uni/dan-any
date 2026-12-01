// 相似度接口（计划 §6.5 P4）：只建立 RELATION_SIMILAR 关系，不作为破坏性去重。
// 内置 SimpleSimilarity 是参考实现（全对比较 O(n²)）；大规模场景由 Host 注入
// 带索引的 SimilarityAlgorithm 实现。

///|
const SIMILARITY_ALGO_ID : String = "dan_any.processing.similarity.simple"

///|
const SIMILARITY_ALGO_VERSION : String = "1"

///|
/// 内置算法参数（权重不必和为 1，计算时按总和归一）
#derive(Eq, Debug)
pub(all) struct SimilarityParams {
  time_window_ms : UInt32
  text_weight : Double
  time_weight : Double
  author_weight : Double
  require_exact_text : Bool // true：文本不同直接判 0（保守，避免误报）
}

///|
pub fn SimilarityParams::default() -> Self {
  {
    time_window_ms: 10000U,
    text_weight: 0.6,
    time_weight: 0.25,
    author_weight: 0.15,
    require_exact_text: true,
  }
}

///|
/// 相似度算法接口：算法、版本、置信度可追踪
pub(open) trait SimilarityAlgorithm {
  fn info(self : Self) -> AlgorithmInfo
  ///| 0..1；0 表示不可比/不相似
  fn score(self : Self, a : @v3.Danmaku, b : @v3.Danmaku) -> Double
}

///|
/// 内置参考实现
#derive(Eq, Debug)
pub(all) struct SimpleSimilarity {
  params : SimilarityParams
}

///|
pub fn SimpleSimilarity::new(params : SimilarityParams) -> Self {
  { params, }
}

///|
pub fn SimpleSimilarity::default() -> Self {
  { params: SimilarityParams::default(), }
}

///|
fn text_of(d : @v3.Danmaku) -> String? {
  match d.content {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::Text(t) => Some(t)
        _ => None
      }
    None => None
  }
}

///|
fn position_of(d : @v3.Danmaku) -> UInt32 {
  match d.time {
    Some(t) => t.position_ms
    None => 0U
  }
}

///|
fn author_key_of(d : @v3.Danmaku) -> String? {
  match d.author {
    Some(a) =>
      match a.id {
        Some(id) => Some("\{id.id}@\{id.domain}")
        None => None
      }
    None => None
  }
}

///|
pub impl SimilarityAlgorithm for SimpleSimilarity with fn info(self) {
  ignore(self)
  { id: SIMILARITY_ALGO_ID, version: SIMILARITY_ALGO_VERSION, }
}

///|
pub impl SimilarityAlgorithm for SimpleSimilarity with fn score(self, a, b) {
  let ta = text_of(a)
  let tb = text_of(b)
  match (ta, tb) {
    (Some(x), Some(y)) => {
      if self.params.require_exact_text && x != y {
        return 0.0
      }
      let text_score = if x == y { 1.0 } else { 0.0 }
      let diff = (position_of(a).to_int64() - position_of(b).to_int64()).abs()
      let window = self.params.time_window_ms.to_int64()
      let time_score = if window <= 0L {
        if diff == 0L {
          1.0
        } else {
          0.0
        }
      } else if diff >= window {
        0.0
      } else {
        1.0 - diff.to_double() / window.to_double()
      }
      let author_score = match (author_key_of(a), author_key_of(b)) {
        (Some(x2), Some(y2)) => if x2 == y2 { 1.0 } else { 0.0 }
        _ => 0.0
      }
      let total_weight = self.params.text_weight +
        self.params.time_weight +
        self.params.author_weight
      if total_weight <= 0.0 {
        return 0.0
      }
      (
        text_score * self.params.text_weight +
        time_score * self.params.time_weight +
        author_score * self.params.author_weight
      ) /
      total_weight
    }
    _ => 0.0
  }
}

///| 找出相似记录并产出关系（score ≥ threshold 且 > 0）。

///|
/// source/target 按 record id 字典序排列，跨输入顺序一致。
pub fn find_similar(
  records : Array[@v3.DanmakuRecord],
  algorithm : &SimilarityAlgorithm,
  threshold : Double,
  created_at_ms : UInt64?,
) -> Array[@v3.DanmakuRelation] {
  let relations : Array[@v3.DanmakuRelation] = []
  let info = algorithm.info()
  let n = records.length()
  for i in 0..<n {
    let ri = records[i]
    match ri.data {
      Some(di) => {
        let mut j = i + 1
        while j < n {
          let rj = records[j]
          match rj.data {
            Some(dj) => {
              let s = algorithm.score(di, dj)
              if s >= threshold && s > 0.0 {
                let (src, tgt) = if ri.id <= rj.id {
                  (ri.id, rj.id)
                } else {
                  (rj.id, ri.id)
                }
                add_relation(
                  relations,
                  make_relation(
                    src,
                    tgt,
                    @v3.RELATION_SIMILAR,
                    info.id,
                    info.version,
                    Some(s),
                    created_at_ms,
                  ),
                )
                |> ignore
              }
            }
            None => ()
          }
          j += 1
        }
      }
      None => ()
    }
  }
  relations
}
