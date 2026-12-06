// 优酷（Youku）弹幕 JSON 适配器。
//
// v2 参照：git show main:src/adapters/youku.ts（YoukuAdapter / YoukuMetadata）。
// 字段语义与去向见 adapters/youku/common/src/sem/sem.mbt 头注释的字段去向总表。
//
// == 输入：三种 envelope（同构 item 形态）==
// 1) mtop 原始响应 {api,data:{result:"<JSON 字符串>"},ret,traceId,v}
// 2) mtop 内层     {code:1,cost,data:{result:[...],count,scm}}
// 3) CDN 分片      {code:1,message,cost,data:{list:[...],count,scm},...}
// 判别与提取见 envelopes.mbt。
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 全部原始标量进扩展 → 无 FieldLoss 时 EXACT_SEMANTIC。
// - 不发 size_px / opacity（官方两客户端都不读）；不发 WeightSignal（官方无公式）。
// - 空文本弹幕跳过（validate_record 拒绝空内容）→ FieldLoss + PARTIAL。
// - propertis 解析失败 → 记录仍导入，位置/颜色缺失，记 FieldLoss + PARTIAL。
// - 回复字段只存扩展，不建 DanmakuRelation（官方无消费点证据）。
//
// == 反向转换器（§22/§23）==
// - item.dan_any="lossy" → AdapterError::LossyReimportRejected
// - item.dan_any=HEX（内嵌 DanmakuRecord，content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const YOUKU_JSON_ID : String = "dan_any.adapter.youku-json"

///|
const YOUKU_ADAPTER_VERSION : String = "0.1.0"

///|
/// 优酷弹幕 JSON 适配器
#derive(Eq)
pub struct YoukuJsonAdapter {
  /// 媒体标识（item 自带 iid，此处是离线文件缺失 iid 时的兜底）
  media_id : String
}

///|
pub fn YoukuJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
pub fn YoukuJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
fn json_to_int64(jv : @jsonlib.Json?) -> Int64? {
  match jv {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= -9.2233720368547758e18 && n <= 9.2233720368547758e18 {
        Some(n.to_int64())
      } else {
        None
      }
    Some(@jsonlib.Json::String(s)) => @json_ext.parse_int64_str(s)
    _ => None
  }
}

///|
fn jstr_opt(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// 源 id：数字优先（item 的 id 是 number），非数字串兜底
fn src_id_str(map : Map[String, @jsonlib.Json]) -> String {
  match json_to_int64(map.get("id")) {
    Some(v) => v.to_string()
    None =>
      match jstr_opt(map, "id") {
        Some(s) => s
        None => ""
      }
  }
}

///|
/// 源作者：uid（不与 ouid/uid2 合并——实测 817/2591 条 uid≠ouid）
fn src_author(map : Map[String, @jsonlib.Json]) -> String {
  let uid = match jstr_opt(map, "uid") {
    Some(s) => s
    None => ""
  }
  if uid == "" || uid == "0" {
    "anonymous"
  } else {
    uid
  }
}

///|
/// 源媒体：item 的 iid（vid）优先，适配器配置兜底
fn src_media(of : YoukuJsonAdapter, map : Map[String, @jsonlib.Json]) -> String {
  match jstr_opt(map, "iid") {
    Some(s) =>
      if s != "" {
        s
      } else {
        of.media_id
      }
    None => of.media_id
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for YoukuJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: YOUKU_JSON_ID, version: YOUKU_ADAPTER_VERSION, platform: "youku", carrier: "json", format_version: None, source: None, }
}

///|
/// 检测：三种 envelope 任一命中（判别见 envelopes.mbt；已核对不与其它平台 JSON 冲突）
pub impl @adapter_api.DanmakuAdapter for YoukuJsonAdapter with fn detect(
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
pub impl @adapter_api.DanmakuAdapter for YoukuJsonAdapter with fn import_bytes(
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
    None =>
      raise @adapter_api.AdapterError::MalformedInput(
        "无法从 envelope 提取条目数组（data.result 字符串二次解析失败？）",
      )
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "playat 单位为毫秒（实测 2591 条中 1540 条不是 10 的整数倍；仅 873 条是 1000 的整数倍）→ position_ms 整数直取",
  )
  notes.push(
    "不发 size_px：官方 APK 解析器读的键表里没有 size，官方网页组件 danmuprop.size 命中 0；字号由客户端本地设置（APK 18/20/22/24，网页 27/36/42/54）",
  )
  notes.push(
    "不发 opacity：propertis.alpha 实测恒 1 且 APK/网页两客户端都不读",
  )
  notes.push(
    "不发 WeightSignal：官方只有 extFields.voteUp 点赞计数，无权重合成公式；v2 的 ceil(log2(n+1)) 是 dan-any 自造",
  )
  notes.push(
    "pos 按官方映射 4→TOP / 6→BOTTOM / 其余→SCROLL_RTL（j.f1.y0.e.o.e.e）；网页端 prepareBarrage 强制改写滚动属渲染端策略",
  )
  notes.push(
    "createtime 无时区后缀 → 按北京时间（UTC+8，优酷发送时间恒为北京时间、无夏令时）解析；失败不置 send_time",
  )
  notes.push(
    "回复字段（rootId/parentId/refId/replyFlag/replyId/replyUid/replyContent）只进扩展，不建 DanmakuRelation（官方无消费点证据）",
  )
  // ---- envelope 级文档元数据（不属于任何单条 item，但不能丢）----
  let doc_fields : Array[(String, @jsonlib.Json)] = []
  let dm = doc_of(env)
  for key in dm.keys() {
    match dm.get(key) {
      Some(v) => doc_fields.push((key, v))
      None => ()
    }
  }
  let doc_ext : @v3.ExtensionPayload = youku_ext(
    @sem.YOUKU_EXT_DOC,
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
    let dan_any_str = match map.get(@sem.YOUKU_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "youku \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "youku \{tag} 有损转换产物不允许反向还原（id=\{src_id_str(map)}）",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("youku \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威（id/语义/digest 全取内嵌值）
        records.push(restored)
        let media = src_media(self, map)
        let danmaku_id = src_id_str(map)
        let author = src_author(map)
        let origin_id = @identity.origin_id_v1(
          @sem.YOUKU_PLATFORM,
          media_id=media,
          danmaku_id=danmaku_id,
          author_id=author,
        )
        let restored_tip = youku_ext(
          @sem.YOUKU_EXT_RESTORED,
          @json_ext.jobj([
            ("carrier", @jsonlib.Json::string(@sem.YOUKU_DAN_ANY_FIELD)),
          ]).stringify(),
        )
        let extensions = build_extensions(map, [doc_ext, restored_tip])
        if danmaku_id != "" {
          extensions.push(@json_ext.make_platform_id_ext(@sem.YOUKU_PLATFORM, danmaku_id))
        }
        origins.push({
          id: origin_id,
          platform: @sem.YOUKU_PLATFORM,
          format: "youku.json",
          source_media: Some({ platform: @sem.YOUKU_PLATFORM, media_id: media }),
          source_danmaku: Some({ domain: @sem.YOUKU_PLATFORM, id: danmaku_id }),
          source_author: Some({ domain: @sem.YOUKU_PLATFORM, id: author }),
          adapter_id: YOUKU_JSON_ID,
          adapter_version: YOUKU_ADAPTER_VERSION,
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
    let content = match jstr_opt(map, "content") {
      Some(s) => s
      None => {
        losses.push({
          field_path: "\{tag}.content",
          reason: "content 缺失或非字符串，已跳过该条",
        })
        index += 1
        continue
      }
    }
    if content.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.content",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容，对齐 AKP TextUtils.isEmpty → null），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- propertis ----
    let prop_raw = match jstr_opt(map, "propertis") {
      Some(s) => s
      None => {
        // 非字符串形态（null/数字/对象）：标准侧拿不到位置/颜色，必须记损失
        match map.get("propertis") {
          Some(_) =>
            losses.push({
              field_path: "\{tag}.propertis",
              reason: "propertis 非字符串（形态不符），位置/颜色缺省，原始值保留于 youku.raw",
            })
          None => ()
        }
        ""
      }
    }
    let prop : Map[String, @jsonlib.Json] = match @sem.read_propertis(prop_raw) {
      Some(p) => p
      None => {
        if prop_raw != "" {
          losses.push({
            field_path: "\{tag}.propertis",
            reason: "propertis 解析失败（原始串保留于 youku.style.property_raw）",
          })
        }
        Map([])
      }
    }
    // ---- 时间（毫秒直取）----
    let position_ms : UInt32? = match json_to_int64(map.get("playat")) {
      Some(v) =>
        match @sem.playat_to_position_ms(v) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}.playat",
              reason: "playat=\{v} 非法（负数或超毫秒上限），时间置空",
            })
            None
          }
        }
      None => {
        losses.push({
          field_path: "\{tag}.playat",
          reason: "playat 缺失或非数字，时间置空（v2 静默当 0，v3 不伪造）",
        })
        None
      }
    }
    // ---- 定位（pos）----
    let placement = match @sem.prop_int(prop, "pos") {
      Some(p) => @sem.pos_to_placement(p)
      None => @v3.Placement::PLACEMENT_SCROLL_RTL // 官方缺省 = 滚动
    }
    // ---- 颜色 ----
    let color_argb = @sem.parse_color_argb(prop.get("color"))
    // ---- 标签（皮肤/特效 → ADVANCED + Native）----
    let tags : Array[@v3.Tag] = []
    let needs_native = @sem.needs_native(prop)
    if needs_native {
      tags.push(@v3.Tag::TAG_ADVANCED)
    }
    // ---- 作者 / 媒体 ----
    let author_str = src_author(map)
    let media = src_media(self, map)
    let danmaku_id = src_id_str(map)
    // ---- 发送时间（本地＝北京时间）----
    let send_time : @protobuf.Timestamp? = match jstr_opt(map, "createtime") {
      Some(s) => {
        match @sem.createtime_to_unix_secs(s) {
          Some(secs) => Some({ seconds: secs, nanos: 0 })
          None => {
            losses.push({
              field_path: "\{tag}.createtime",
              reason: "createtime=\"\{s}\" 无法解析，send_time 不置（不伪造，计划 §5.2）",
            })
            None
          }
        }
      }
      None => {
        // 非字符串形态（null/数字/对象）：标准侧拿不到发送时间，原值已进 raw，必须记损失
        match map.get("createtime") {
          Some(_) =>
            losses.push({
              field_path: "\{tag}.createtime",
              reason: "createtime 非字符串（形态不符），send_time 不置，原始值保留于 youku.raw",
            })
          None => ()
        }
        None
      }
    }
    // ---- 语义体 ----
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None })
        None => None
      },
      author: Some({ id: Some({ domain: @sem.YOUKU_PLATFORM, id: author_str }) }),
      classification: Some({ tags, }),
      appearance: Some({
        placement,
        font: Some({
          // 官方两客户端都不读 propertis.size
          size_px: None,
          color_argb,
          // 官方两客户端都不读 propertis.alpha
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({
        body: if needs_native {
          // 皮肤/特效弹幕：原文进 Native（自带渲染语义），TAG_ADVANCED 与之共存
          @v3.DanmakuContent_Body::Native(utf8(content))
        } else {
          @v3.DanmakuContent_Body::Text(content)
        },
      }),
      send_time,
    }
    let record_id = idp.new_record_id()
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    let origin_id = @identity.origin_id_v1(
      @sem.YOUKU_PLATFORM,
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
      extensions.push(@json_ext.make_platform_id_ext(@sem.YOUKU_PLATFORM, danmaku_id))
    }
    origins.push({
      id: origin_id,
      platform: @sem.YOUKU_PLATFORM,
      format: "youku.json",
      source_media: Some({ platform: @sem.YOUKU_PLATFORM, media_id: media }),
      source_danmaku: Some({ domain: @sem.YOUKU_PLATFORM, id: danmaku_id }),
      source_author: Some({ domain: @sem.YOUKU_PLATFORM, id: author_str }),
      adapter_id: YOUKU_JSON_ID,
      adapter_version: YOUKU_ADAPTER_VERSION,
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
pub impl @adapter_api.StreamParsable for YoukuJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力（优酷 CDN / mtop-inner；mtop 原始字符串形态回退 Whole）。
pub fn YoukuJsonAdapter::streaming(self : YoukuJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["list", "result"],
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
