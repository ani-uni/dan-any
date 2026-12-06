// 爱壹帆 / 酷播（aiyifan / iyf.tv / kubb.tv）弹幕 JSON 适配器。
//
// 字段语义与去向见 adapters/aiyifan/common/src/sem/sem.mbt 头注释的字段去向总表。
// envelope 判别见 envelopes.mbt。
//
// == 输入：两种 envelope（同构 item 形态）==
// 1) Web 通道 {ret:200, data:{code:0, msg, info:[...]}, msg}
//    m10.*/api/video/getBarrage?cinema=1&page=1&size=N&uniqueKey={lid}_{vid}
// 2) App 通道 {ret:200, data:{list:[...]}, msg}
//    api.tripdata.app/api/Video/GetBarrages?mediaKey=&videoId=&videoType=
// 3) 兜底：根级裸数组（供宿主裁剪后的条目数组）
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 全部原始标量进扩展 → 无 FieldLoss 时 EXACT_SEMANTIC。
// - 不发 size_px / opacity（格式里没有字号与透明度字段，官方客户端本地设置）。
// - 不发 WeightSignal（只有 good 点赞计数，无合成公式）。
// - 不置 send_time：addTime 是发送者本地墙钟 + 伪造 Z，绝对时刻不可恢复（记 FieldLoss）。
// - 空文本弹幕跳过（validate_record 拒绝空内容）→ FieldLoss + PARTIAL。
//
// == 反向转换器（§22/§23）==
// - item.dan_any="lossy" → AdapterError::LossyReimportRejected
// - item.dan_any=HEX（内嵌 DanmakuRecord，content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const AIYIFAN_JSON_ID : String = "dan_any.adapter.aiyifan-json"

///|
const AIYIFAN_ADAPTER_VERSION : String = "0.1.0"

///|
/// 爱壹帆弹幕 JSON 适配器
#derive(Eq)
pub struct AiyifanJsonAdapter {
  /// 媒体标识（item 自带 lid/vid 时优先；此处是离线文件缺失时的兜底）
  media_id : String
}

///|
pub fn AiyifanJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn AiyifanJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
fn jstr_opt(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// 数值（Number）→ Double；字符串数字不接（官方两通道都发数字）
fn jnum_opt(m : Map[String, @jsonlib.Json], key : String) -> Double? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => Some(n)
    _ => None
  }
}

///|
/// 数值（Number）→ Int
fn jint_opt(m : Map[String, @jsonlib.Json], key : String) -> Int? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) => Some(n.to_int())
    _ => None
  }
}

///|
/// 数值 → Int64（用于 uid 这类可能超 Int32 的字段）
fn jint64_opt(m : Map[String, @jsonlib.Json], key : String) -> Int64? {
  match m.get(key) {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= -9.2233720368547758e18 && n <= 9.2233720368547758e18 {
        Some(n.to_int64())
      } else {
        None
      }
    _ => None
  }
}

///|
/// 源弹幕 id：guid（官方两通道都有；空串时退化为 Ordinal 描述）
fn src_danmaku_id(map : Map[String, @jsonlib.Json]) -> String {
  match jstr_opt(map, "guid") {
    Some(s) => s
    None => ""
  }
}

///|
/// 源作者：uid（0/缺失 → anonymous，不伪造）。
///
/// 官方两通道都发**数字**，但字符串形态也接（否则 `uid:"123"` 会既变 anonymous
/// 又从 raw 摘掉 —— 标准语义与扩展双双丢失）。
fn src_author(map : Map[String, @jsonlib.Json]) -> String {
  match map.get("uid") {
    Some(@jsonlib.Json::Number(_, ..)) =>
      match jint64_opt(map, "uid") {
        Some(v) =>
          if v == 0L {
            "anonymous"
          } else {
            v.to_string()
          }
        None => "anonymous"
      }
    Some(@jsonlib.Json::String(s)) =>
      if s == "" || s == "0" {
        "anonymous"
      } else {
        s
      }
    _ => "anonymous"
  }
}

///|
/// 源媒体：uniqueKey = `{lid}_{vid}`（官方 uniqueKey 就是这两段拼的，实测 35448_877900）
fn src_media(of : AiyifanJsonAdapter, map : Map[String, @jsonlib.Json]) -> String {
  let lid = jint64_opt(map, "lid")
  let vid = jint64_opt(map, "vid")
  match (lid, vid) {
    (Some(l), Some(v)) => "\{l}_\{v}"
    _ => of.media_id
  }
}

///|
/// 源媒体：若 item 无 lid/vid，尝试从适配器配置或 guid 之外的信息兜底
fn media_or_fallback(of : AiyifanJsonAdapter, map : Map[String, @jsonlib.Json]) -> String {
  let m = src_media(of, map)
  if m != "" {
    m
  } else {
    of.media_id
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for AiyifanJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: AIYIFAN_JSON_ID,
    version: AIYIFAN_ADAPTER_VERSION,
    platform: "aiyifan", carrier: "json", format_version: None, source: None,
  }
}

///|
/// 检测：两种 envelope 或裸数组任一命中（判别见 envelopes.mbt；已核对不与其它平台冲突）
pub impl @adapter_api.DanmakuAdapter for AiyifanJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  match detect_envelope(bytes) {
    Some(_) => true
    None => false
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for AiyifanJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.ImportBatch raise {
  let env = match detect_envelope(bytes) {
    Some(e) => e
    None => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let items = match items_of(env) {
    Some(a) => a
    None => raise @adapter_api.AdapterError::MalformedInput("无法从 envelope 提取条目数组")
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "position 0/1/2 → SCROLL_RTL/TOP/BOTTOM（APK com.ppde.ppcd.video.danmaku.b.<init>：0→mode1、1→mode5、2→mode4）",
  )
  notes.push(
    "second 秒 → position_ms（×1000 四舍五入）；App 通道已被服务端截断成整型，Web 通道有毫秒精度",
  )
  notes.push(
    "不发 size_px / opacity：格式里没有任何字号与透明度字段（font 恒空），APK 与网页都完全由客户端本地档位决定",
  )
  notes.push("不发 WeightSignal：官方只有 good 点赞计数，无等级折算与合成公式")
  notes.push(
    "不置 send_time：addTime 是发送者本地墙钟且带伪造 Z 后缀（客户端 split(\"GMT\")[0]+\" UTC\"），绝对时刻不可恢复；原串进 aiyifan.time",
  )
  notes.push(
    "color 原串无条件进 aiyifan.style.color_raw：alpha=FF 的 8 位形态规范化后会变 6 位，大小写也会被归一，只有原串能保证往返字节一致",
  )
  notes.push("contxt 按纯文本：Web 端用 innerHTML 渲染，但实测 2986 条 HTML 标签命中 0，原串原样保留")
  // ---- envelope 级文档元数据 ----
  let doc_fields : Array[(String, @jsonlib.Json)] = []
  let dm = doc_of(env)
  for key in dm.keys() {
    match dm.get(key) {
      Some(v) => doc_fields.push((key, v))
      None => ()
    }
  }
  let doc_ext : @v3.ExtensionPayload = aiyifan_ext(
    @sem.AIYIFAN_EXT_DOC,
    @json_ext.jobj(doc_fields).stringify(),
  )
  let mut index = 0
  for item in items {
    let tag = "[\{index}]"
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({ field_path: "\{tag}", reason: "非对象元素，已跳过" })
        index += 1
        continue
      }
    }
    // ---- 反向转换器载体 ----
    let dan_any_str = match map.get(@sem.AIYIFAN_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "aiyifan \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "aiyifan \{tag} 有损转换产物不允许反向还原（guid=\{src_danmaku_id(map)}）",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("aiyifan \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威（id/语义/digest 全取内嵌值）
        records.push(restored)
        let media = media_or_fallback(self, map)
        let danmaku_id = src_danmaku_id(map)
        let author = src_author(map)
        let origin_id = @identity.origin_id_v1(
          @sem.AIYIFAN_PLATFORM,
          media_id=media,
          danmaku_id=danmaku_id,
          author_id=author,
        )
        let restored_tip = aiyifan_ext(
          @sem.AIYIFAN_EXT_RESTORED,
          @json_ext.jobj([
            ("carrier", @jsonlib.Json::string(@sem.AIYIFAN_DAN_ANY_FIELD)),
          ]).stringify(),
        )
        let extensions = build_extensions(map, [doc_ext, restored_tip])
        if danmaku_id != "" {
          extensions.push(@json_ext.make_platform_id_ext(@sem.AIYIFAN_PLATFORM, danmaku_id))
        }
        origins.push({
          id: origin_id,
          platform: @sem.AIYIFAN_PLATFORM,
          format: "aiyifan.json",
          source_media: Some({ platform: @sem.AIYIFAN_PLATFORM, media_id: media }),
          source_danmaku: Some({ domain: @sem.AIYIFAN_PLATFORM, id: danmaku_id }),
          source_author: Some({ domain: @sem.AIYIFAN_PLATFORM, id: author }),
          adapter_id: AIYIFAN_JSON_ID,
          adapter_version: AIYIFAN_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.Fidelity::FIDELITY_EXACT_SEMANTIC,
            note: Some("标准语义由 dan-any 内嵌无损还原（content_digest 复核通过）"),
          }),
          imported_at_ms: None,
          extensions,
        })
        links.push({
          record_id: restored.id,
          origins: [
            {
              origin_id,
              locator: Some({
                locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()),
              }),
              raw: None,
            },
          ],
        })
        index += 1
        continue
      }
      @sem.DanAnyDecodeResult::Empty => ()
    }
    // ---- 内容（空/纯空白跳过）----
    let content = match jstr_opt(map, "contxt") {
      Some(s) => s
      None => {
        losses.push({
          field_path: "\{tag}.contxt",
          reason: "contxt 缺失或非字符串，已跳过该条",
        })
        index += 1
        continue
      }
    }
    if content.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.contxt",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 时间（秒 → 毫秒）----
    let position_ms : UInt32? = match jnum_opt(map, "second") {
      Some(sec) =>
        match @sem.second_to_position_ms(sec) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}.second",
              reason: "second=\{sec} 非法（负数或超毫秒上限），时间置空",
            })
            None
          }
        }
      None => {
        losses.push({
          field_path: "\{tag}.second",
          reason: "second 缺失或非数值，时间置空（不伪造）",
        })
        None
      }
    }
    // ---- 定位（position）----
    let placement = match jint_opt(map, "position") {
      Some(p) =>
        if @sem.is_valid_position(p) {
          @sem.position_to_placement(p)
        } else {
          losses.push({
            field_path: "\{tag}.position",
            reason: "position=\{p} 不在官方 0/1/2 三值内，按滚动处理",
          })
          @sem.position_to_placement(p)
        }
      None => {
        losses.push({
          field_path: "\{tag}.position",
          reason: "position 缺失或非数值，按滚动处理（官方缺省）",
        })
        @v3.Placement::PLACEMENT_SCROLL_RTL
      }
    }
    // ---- 颜色 ----
    let color_argb = match jstr_opt(map, "color") {
      Some(s) =>
        match @sem.parse_color_argb(s) {
          Some(c) => Some(c)
          None =>
            // 空串（实测 57/2986 条）与畸形串都表示"未设置"：不置 color_argb、
            // 也不记损失（客户端就是回退白色的合法行为）。原串已无条件进 style.color_raw。
            None
        }
      None => {
        // 非字符串形态：标准侧拿不到颜色，必须记损失（原值留在 raw）
        match map.get("color") {
          Some(_) =>
            losses.push({
              field_path: "\{tag}.color",
              reason: "color 非字符串（形态不符），颜色不置，原始值保留于 aiyifan.raw",
            })
          None => ()
        }
        None
      }
    }
    // ---- 标签 ----
    let tags : Array[@v3.Tag] = []
    // ---- 作者 / 媒体 ----
    let author_str = src_author(map)
    let media = media_or_fallback(self, map)
    let danmaku_id = src_danmaku_id(map)
    // ---- 发送时间：不置（addTime 是本地墙钟 + 伪造 Z，见 sem.mbt 头注释）----
    match jstr_opt(map, "addTime") {
      Some(s) =>
        if @sem.is_plausible_add_time(s) {
          losses.push({
            field_path: "\{tag}.addTime",
            reason: "addTime=\"\{s}\" 是发送者本地墙钟且带伪造 Z 后缀，绝对时刻不可恢复；秒级已截断，send_time 不置（原串保留于 aiyifan.time）",
          })
        } else {
          losses.push({
            field_path: "\{tag}.addTime",
            reason: "addTime=\"\{s}\" 形态不合法，send_time 不置（原串保留于 aiyifan.time）",
          })
        }
      None =>
        // App 通道没有 addTime：不是损失，格式本身就不提供
        ()
    }
    // ---- 语义体 ----
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None })
        None => None
      },
      author: Some({ id: Some({ domain: @sem.AIYIFAN_PLATFORM, id: author_str }) }),
      classification: Some({ tags, }),
      appearance: Some({
        placement,
        font: Some({
          // 格式里没有字号字段（官方两客户端都由本地档位决定）
          size_px: None,
          color_argb,
          // 格式里没有透明度字段
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({
        // 纯文本（Web 端 innerHTML 渲染但实测无标签；不解析 HTML）
        body: @v3.DanmakuContent_Body::Text(content),
      }),
      send_time: None,
    }
    let record_id = idp.new_record_id()
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    let origin_id = @identity.origin_id_v1(
      @sem.AIYIFAN_PLATFORM,
      media_id=media,
      danmaku_id=danmaku_id,
      author_id=author_str,
    )
    let semantic_fidelity = if losses
      .iter()
      .any(l => l.field_path.has_prefix(tag + ".")) {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    let extensions = build_extensions(map, [doc_ext])
    if danmaku_id != "" {
      extensions.push(@json_ext.make_platform_id_ext(@sem.AIYIFAN_PLATFORM, danmaku_id))
    }
    origins.push({
      id: origin_id,
      platform: @sem.AIYIFAN_PLATFORM,
      format: "aiyifan.json",
      source_media: Some({ platform: @sem.AIYIFAN_PLATFORM, media_id: media }),
      source_danmaku: Some({ domain: @sem.AIYIFAN_PLATFORM, id: danmaku_id }),
      source_author: Some({ domain: @sem.AIYIFAN_PLATFORM, id: author_str }),
      adapter_id: AIYIFAN_JSON_ID,
      adapter_version: AIYIFAN_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      }),
      imported_at_ms: None,
      extensions,
    })
    links.push({
      record_id,
      origins: [
        {
          origin_id,
          locator: Some({
            locator: @v3.RecordLocator_Locator::Ordinal(index.reinterpret_as_uint()),
          }),
          raw: None,
        },
      ],
    })
    index += 1
  }
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes },
    ],
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for AiyifanJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn AiyifanJsonAdapter::streaming(self : AiyifanJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["info", "list"],
      })
    },
    parse_context: fn(prefix : Bytes) -> @import_contract.ImportContext? {
      @import_contract.json_context(
        prefix,
        fn(mini : Bytes, idp : &@identity.RecordIdProvider) -> @v3.ImportBatch? {
          let adapter : &@adapter_api.DanmakuAdapter = self
          let r : Result[@v3.ImportBatch, Error] = try Ok(
            adapter.import_bytes(mini, idp),
          ) catch {
            e => Err(e)
          }
          match r {
            Ok(b) => Some(b)
            Err(_) => None
          }
        },
        fn(_n) { false },
        fn(o, _ordinal) { o },
      )
    },
  }
}
