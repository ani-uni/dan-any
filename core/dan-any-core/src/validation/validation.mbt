// 语义验证（计划 §6.1、§9 P1）。
// 所有外部输入先 Decode 再 Validate，之后才进入要求合法数据的 Processing API。
// 约定：issues 为空 = 通过。每个 issue 带稳定细分码 + 字段路径（一级码均为 VALIDATION_ERROR）。

///|
/// 稳定细分验证码
const CODE_MISSING_CONTENT : String = "MISSING_CONTENT"

///|
const CODE_EMPTY_TEXT : String = "EMPTY_TEXT"

///|
const CODE_TAG_INCONSISTENT : String = "TAG_INCONSISTENT"

///|
const CODE_MISSING_RECORD_ID : String = "MISSING_RECORD_ID"

///|
const CODE_MISSING_DATA : String = "MISSING_DATA"

///|
const CODE_DIGEST_ALGORITHM_EMPTY : String = "DIGEST_ALGORITHM_EMPTY"

///|
const CODE_DIGEST_LENGTH_MISMATCH : String = "DIGEST_LENGTH_MISMATCH"

///|
const CODE_GRADIENT_TOO_FEW_STOPS : String = "GRADIENT_TOO_FEW_STOPS"

///|
const CODE_GRADIENT_POSITION_OUT_OF_RANGE : String =
  "GRADIENT_POSITION_OUT_OF_RANGE"

///|
/// 验证问题：稳定码 + 字段路径 + 人读信息
#derive(Eq, Debug)
pub struct ValidationIssue {
  code : String
  path : String
  message : String
}

///|
/// 校验完整记录（身份壳 + 语义体 + 摘要）
pub fn validate_record(r : @v3.DanmakuRecord) -> Array[ValidationIssue] {
  let issues = []
  if r.id.is_empty() {
    issues.push(ValidationIssue::{
      code: CODE_MISSING_RECORD_ID,
      path: "id",
      message: "record id 必须非空（建议 UUIDv7）",
    })
  }
  match r.data {
    Some(data) => issues.append(validate_danmaku(data))
    None =>
      issues.push(ValidationIssue::{
        code: CODE_MISSING_DATA,
        path: "data",
        message: "DanmakuRecord.data 必须设置",
      })
  }
  match r.content_digest {
    Some(digest) => issues.append(validate_digest(digest, "content_digest"))
    None =>
      issues.push(ValidationIssue::{
        code: CODE_DIGEST_ALGORITHM_EMPTY,
        path: "content_digest",
        message: "content_digest 必须设置（由 Core 计算）",
      })
  }
  issues
}

///|
/// 校验语义体
pub fn validate_danmaku(d : @v3.Danmaku) -> Array[ValidationIssue] {
  let issues = []
  // 内容必须存在且非空
  match d.content {
    Some(content) =>
      match content.body {
        @v3.DanmakuContent_Body::NotSet =>
          issues.push(ValidationIssue::{
            code: CODE_MISSING_CONTENT,
            path: "data.content.body",
            message: "弹幕内容必须设置（text/rich_text/native 三选一）",
          })
        @v3.DanmakuContent_Body::Text(text) =>
          if text.is_empty() {
            issues.push(ValidationIssue::{
              code: CODE_EMPTY_TEXT,
              path: "data.content.body.text",
              message: "纯文本弹幕内容不得为空",
            })
          }
        _ => ()
      }
    None =>
      issues.push(ValidationIssue::{
        code: CODE_MISSING_CONTENT,
        path: "data.content",
        message: "弹幕内容必须设置",
      })
  }
  // tag 一致性：TAG_ADVANCED 的载体应为原生高级弹幕内容；已降级（TAG_DOWNGRADED）的记录载体为文本/富文本
  match d.classification {
    Some(cls) => {
      let advanced = has_tag(cls, @v3.Tag::TAG_ADVANCED)
      let downgraded = has_tag(cls, @v3.Tag::TAG_DOWNGRADED)
      let is_native = match d.content {
        Some(c) =>
          match c.body {
            @v3.DanmakuContent_Body::Native(_) => true
            _ => false
          }
        None => false
      }
      match @rules.check_tag_consistency(advanced, downgraded, is_native) {
        @rules.TagOk => ()
        @rules.AdvancedNeedsNative =>
          issues.push(ValidationIssue::{
            code: CODE_TAG_INCONSISTENT,
            path: "data.classification.tags",
            message: "TAG_ADVANCED 要求 content.body 为 native（计划 §5.3）",
          })
        @rules.DowngradedStillNative =>
          issues.push(ValidationIssue::{
            code: CODE_TAG_INCONSISTENT,
            path: "data.classification.tags",
            message: "TAG_DOWNGRADED 要求 content.body 不再是 native",
          })
        @rules.DowngradedNeedsAdvanced =>
          issues.push(ValidationIssue::{
            code: CODE_TAG_INCONSISTENT,
            path: "data.classification.tags",
            message: "TAG_DOWNGRADED 必须与 TAG_ADVANCED 共存",
          })
      }
    }
    None => ()
  }
  // 渐变色标：至少两个；位置（若设置）必须在 0..1000。
  match d.appearance {
    Some(app) =>
      match app.font {
        Some(font) =>
          match font.gradient {
            Some(g) => {
              if !@rules.is_valid_gradient_stop_count(g.stops.length()) {
                issues.push(ValidationIssue::{
                  code: CODE_GRADIENT_TOO_FEW_STOPS,
                  path: "data.appearance.font.gradient.stops",
                  message: "gradient.stops 至少 2 个色标",
                })
              }
              for stop in g.stops {
                match stop.position_permille {
                  Some(pos) =>
                    if !@rules.is_valid_permille(pos) {
                      issues.push(ValidationIssue::{
                        code: CODE_GRADIENT_POSITION_OUT_OF_RANGE,
                        path: "data.appearance.font.gradient.stops",
                        message: "gradient stop position_permille 必须在 0..1000",
                      })
                    }
                  None => ()
                }
              }
              match g.angle_deg {
                Some(a) =>
                  if !@rules.is_valid_angle_deg(a) {
                    issues.push(ValidationIssue::{
                      code: CODE_GRADIENT_POSITION_OUT_OF_RANGE,
                      path: "data.appearance.font.gradient.angle_deg",
                      message: "gradient angle_deg 必须在 0..360",
                    })
                  }
                None => ()
              }
            }
            None => ()
          }
        None => ()
      }
    None => ()
  }
  issues
}

///|
/// 校验摘要形态（算法非空 + 长度匹配；值本身在 P2 Semantic Digest 校验）
pub fn validate_digest(
  digest : @v3.Digest,
  path : String,
) -> Array[ValidationIssue] {
  let issues = []
  if digest.algorithm.is_empty() {
    issues.push(ValidationIssue::{
      code: CODE_DIGEST_ALGORITHM_EMPTY,
      path,
      message: "digest.algorithm 必须标注（如 \"sha256\"）",
    })
  }
  let expected_len = match digest.algorithm {
    "sha256" => Some(32)
    _ => None // 未登记的算法不做长度检查，由规约扩展
  }
  if !@rules.is_digest_length_valid(expected_len, digest.value.length()) {
    let n = match expected_len {
      Some(n) => n
      None => 0
    }
    issues.push(ValidationIssue::{
      code: CODE_DIGEST_LENGTH_MISMATCH,
      path,
      message: "digest.value 长度 \{digest.value.length()} 与算法 \{digest.algorithm} 期望 \{n} 不符",
    })
  }
  issues
}

///|
fn has_tag(cls : @v3.Classification, tag : @v3.Tag) -> Bool {
  cls.tags.contains(tag)
}
