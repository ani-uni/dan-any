// ArtPlayer 弹幕 JSON 适配器。
//
// v2 参照：git show main:src/adapters/artplayer.ts（ArtplayerAdapter）。
// 官方参照（2026-11-29 逐行核对）：zhw2590582/ArtPlayer
// `packages/artplayer-plugin-danmuku/src/danmuku.js`（emit 的 scheme / 默认值 /
// 丢弃规则 / border·style 渲染）与官方文档 danmuku 插件页。
//
// 输入（两种容器都接受）：
//   [{"text","time","mode","color","border","style","id"?}, ...]          ← 官方 danmuku 选项形态
//   {"danmuku":[...], "danuni"?:{...}, "dan_any"?:{...}}                   ← v2 导出形态
// 字段语义与去向见 adapters/artplayer/common/src/common/common.mbt 头注释的字段去向总表。
//
// 保真：
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - border/style/color 原串/mode 原始值进扩展（artplayer.style / artplayer.color /
//   artplayer.extra，v2 ExtraArtplayer 对齐）→ EXACT_SEMANTIC。
// - 格式无字号字段（插件字号是播放器级设置）→ 不发 size_px（v2 填 25 无依据）。
// - 格式无发送时间字段 → send_time 缺省不伪造（批级 note，计划 §5.2）。
// - 格式无 weight 字段 → 不发 WeightSignal。
// - 空/纯空白文本跳过（官方 emit 丢弃 + validate_record 拒绝 EMPTY_TEXT）→ FieldLoss。
// - 非 0/1/2 的 mode **整条跳过**（官方 emit 直接 return，v2 折叠为 Normal；
//   v3 跟随官方，原始条目仍由文件级附件字节保真）。
// - 不可映射的 CSS 颜色不静默折叠：FieldLoss + 原串进 artplayer.color。
//
// 反向转换器导入语义（2026-11-29 定案，对齐 §22/§23/§27）：
// - item.dan_any="lossy" → AdapterError::LossyReimportRejected
// - item.dan_any=HEX（内嵌标准 DanmakuRecord，content_digest 复核通过）→
//   无损还原：记录 id/语义取内嵌值；外层字段仍作来源定位
// - 无 dan_any 字段：原生路径（官方 scheme 不校验未声明键，该字段对插件透明）

///|
pub const ARTPLAYER_JSON_ID : String = "dan_any.adapter.artplayer-json"

///|
const ARTPLAYER_ADAPTER_VERSION : String = "0.1.0"

///|
/// ArtPlayer 弹幕 JSON 适配器
#derive(Eq)
pub struct ArtplayerJsonAdapter {
  /// 媒体/播放器编号（v2 ArtplayerAdapter 第二参数 playerID，可空；文件不携带）
  player_id : String
}

///|
pub fn ArtplayerJsonAdapter::new() -> Self {
  { player_id: "", }
}

///|
/// 指定媒体（播放器）编号——对齐 v2 `ArtplayerAdapter(json, playerID)` 入参
pub fn ArtplayerJsonAdapter::with_media_id(player_id : String) -> Self {
  { player_id, }
}

///|
fn bytes_to_string(b : Bytes) -> String raise {
  @utf8.decode(b.clamped_view())
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for ArtplayerJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: ARTPLAYER_JSON_ID, version: ARTPLAYER_ADAPTER_VERSION, platform: "artplayer", carrier: "json", format_version: None, source: None, }
}

///|
/// 检测：数组且首个元素像 artplayer 条目（含 text），或 {danmuku:[...]} 包装
pub impl @adapter_api.DanmakuAdapter for ArtplayerJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"danmuku\"") &&
    !@json_ext.bytes_contains(bytes, "\"danmaku\"") &&
    !@json_ext.bytes_contains(bytes, "\"text\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes)) {
      @jsonlib.Json::Array(arr) =>
        if arr.is_empty() {
          true
        } else {
          is_artplayer_item(arr[0])
        }
      @jsonlib.Json::Object(root) =>
        match root.get("danmuku") {
          Some(@jsonlib.Json::Array(arr)) =>
            if arr.is_empty() {
              true
            } else {
              is_artplayer_item(arr[0])
            }
          _ => false
        }
      _ => false
    },
  ) catch {
    _ => Ok(false)
  }
  match result {
    Ok(v) => v
    Err(_) => false
  }
}

///|
/// 元素是否具备 ArtPlayer 条目特征（text 存在；排除 ddplay/dplayer 形态）
fn is_artplayer_item(jv : @jsonlib.Json) -> Bool {
  match jv {
    @jsonlib.Json::Object(m) =>
      if m.get("text") is Some(_) {
        // ddplay 用 m/p，dplayer 用数组；含 m 的按 ddplay 处理
        m.get("m") is None
      } else {
        false
      }
    _ => false
  }
}

///|
/// 扩展载荷构建
fn ext(_platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  {payload_type,data: utf8(data), }
}

///|
/// JSON 数值段 → 字符串原文（time）
fn num_text(jv : @jsonlib.Json) -> String? {
  match jv {
    @jsonlib.Json::Number(n, repr~) =>
      match repr {
        Some(r) => Some(r.to_string())
        None => Some(n.to_string())
      }
    @jsonlib.Json::String(s) => Some(s)
    _ => None
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for ArtplayerJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let root = @jsonlib.parse(bytes_to_string(bytes), preserve_number_repr=true)
  let (items, root_map) = match root {
    @jsonlib.Json::Array(arr) => (arr, Map([]))
    @jsonlib.Json::Object(m) =>
      match m.get("danmuku") {
        Some(@jsonlib.Json::Array(arr)) => (arr, m)
        _ =>
          raise @adapter_api.AdapterError::MalformedInput(
            "缺少 danmuku 数组（非 ArtPlayer 弹幕 JSON）",
          )
      }
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "time 为秒（官方插件 time 与 art.currentTime 直接比较），毫秒按最近毫秒半值远离零十进制精确舍入",
  )
  notes.push(
    "官方格式无发送时间字段：v2 会填导入时刻，v3 不伪造 send_time",
  )
  notes.push(
    "官方格式条目无字号字段（插件 fontSize=25 属播放器级配置）：v2 填 defaultUniDM.fontsize=25，v3 不发 size_px",
  )
  notes.push(
    "time 缺省/falsy 时官方插件取\"加载时刻+0.5s\"（运行时不确定），v3 置空不伪造（计划 §5.2）",
  )
  // ---- 产物标记 / 升级标记 ----
  if root_map.get(@dan_any.DAN_ANY_KEY) is Some(_) {
    notes.push("检测到 dan_any 产物标记（根级 dan_any 键）：不改变导入行为")
  }
  let upgrade_tip_ext : @v3.ExtensionPayload? = match root_map.get(
    @dan_any.UPGRADE_TIP_KEY,
  ) {
    Some(@jsonlib.Json::Object(tip)) => {
      let tip_message = match tip.get("meassage") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      let tip_version = match tip.get("version") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      let tip_data = match tip.get("data") {
        Some(@jsonlib.Json::String(s)) => s
        _ => ""
      }
      notes.push(
        "检测到 v1/v2 版本标记（danuni tip）：version=\{tip_version} data=\{tip_data}",
      )
      Some(
        ext(
          "danuni",
          @common.ARTPLAYER_UPGRADE_TIP_TYPE,
          @json_ext.jobj([
            ("meassage", @jsonlib.Json::string(tip_message)),
            ("version", @jsonlib.Json::string(tip_version)),
            ("data", @jsonlib.Json::string(tip_data)),
          ])
          .stringify(),
        ),
      )
    }
    _ => None
  }
  let source_media : @v3.MediaIdentifier = {
    platform: @common.ARTPLAYER_PLATFORM,
    media_id: self.player_id,
  }
  let tracker = @identity.DigestOriginTracker::new()
  let mut index = 0
  @progress.begin_import_batch(items.length())
  for item in items {
    @progress.report_advance()
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let map = match item {
      @jsonlib.Json::Object(m) => m
      _ => {
        losses.push({
          field_path: "\{tag}",
          reason: "非对象元素（ArtPlayer 条目形态），已跳过",
        })
        index += 1
        continue
      }
    }
    // ---- 文本（官方必填；空/纯空白整条丢弃）----
    let text = match map.get("text") {
      Some(@jsonlib.Json::String(s)) => s
      _ => {
        losses.push({
          field_path: "\{tag}.text",
          reason: "text 缺失或非字符串（官方 scheme 必填），已跳过该条",
        })
        index += 1
        continue
      }
    }
    if text.trim().is_empty() {
      losses.push({
        field_path: "\{tag}.text",
        reason: "空/纯空白文本（官方 emit 丢弃且 validate_record 拒绝 EmptyText），已跳过该条",
      })
      index += 1
      continue
    }
    // ---- 模式（官方仅 0/1/2，其它整条丢弃）----
    let mode : Int = match map.get("mode") {
      Some(@jsonlib.Json::Number(n, ..)) => n.to_int()
      Some(@jsonlib.Json::String(s)) =>
        match @common.parse_int64_str(s) {
          Some(v) => v.to_int()
          None => {
            losses.push({
              field_path: "\{tag}.mode",
              reason: "mode 非整数（\{s}），官方插件整条丢弃，已跳过该条",
            })
            index += 1
            continue
          }
        }
      Some(@jsonlib.Json::Null) | None => 0 // 官方缺省 mode=0
      _ => {
        losses.push({
          field_path: "\{tag}.mode",
          reason: "mode 类型非法，官方插件整条丢弃，已跳过该条",
        })
        index += 1
        continue
      }
    }
    if !@common.is_known_mode(mode) {
      losses.push({
        field_path: "\{tag}.mode",
        reason: "mode=\{mode} 非官方合法值（0/1/2），官方插件整条丢弃，已跳过该条",
      })
      index += 1
      continue
    }
    // ---- 反向转换器：dan_any 内嵌 ----
    let dan_any_str = match map.get(@common.ARTPLAYER_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "artplayer \{tag}.dan_any 字段非字符串（内嵌载体已损坏）",
        )
      None => ""
    }
    // ---- 身份 ----
    let official_id : String? = match map.get("id") {
      Some(@jsonlib.Json::String(s)) =>
        if s != "" {
          Some(s)
        } else {
          None
        }
      _ => None
    }
    let has_stable_id = official_id is Some(_)
    let item_id = match official_id {
      Some(s) => s
      None => ""
    }
    match @common.decode_dan_any(dan_any_str) {
      @common.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "artplayer \{tag} 有损转换产物不允许反向还原（item id=\{item_id}）",
        )
      @common.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("artplayer \{tag} \{reason}")
      @common.DanAnyDecodeResult::Restored(restored) => {
        records.push(restored)
        let extensions : Array[@v3.ExtensionPayload] = []
        push_style_exts(extensions, map)
        match upgrade_tip_ext {
          Some(t) => extensions.push(t)
          None => ()
        }
        let _restored_meta_idx = @json_ext.intern_origin_meta(origin_metas, {
          platform: @common.ARTPLAYER_PLATFORM,
          format: "artplayer.json",
          source_media: if self.player_id != "" { Some({ platform: @common.ARTPLAYER_PLATFORM, media_id: self.player_id }) } else { None },
          adapter_id: ARTPLAYER_JSON_ID,
          adapter_version: ARTPLAYER_ADAPTER_VERSION,
          default_fidelity: None,
          extensions: [],
        })
        let (origin, link) = @dan_any.build_restored_origin(
          platform=@common.ARTPLAYER_PLATFORM,
          format="artplayer.json",
          adapter_id=ARTPLAYER_JSON_ID,
          adapter_version=ARTPLAYER_ADAPTER_VERSION,
          restored=restored,
          media_id=self.player_id,
          ordinal=index,
          extra_extensions=extensions,
          meta_index=_restored_meta_idx,
        )
        origins.push(origin)
        links.push(link)
        index += 1
        continue
      }
      @common.DanAnyDecodeResult::Empty => ()
    }
    let record_id = match official_id {
      Some(s) => s
      None => idp.new_record_id()
    }
    // ---- 时间（秒 → 毫秒；缺省/falsy 不伪造）----
    let position_ms : UInt32? = match map.get("time") {
      Some(@jsonlib.Json::Null) => None
      Some(t) =>
        match num_text(t) {
          Some(s) =>
            match @common.parse_decimal_seconds_ms(s) {
              Some(ms) =>
                if ms == 0U {
                  // 官方：falsy time 用当前播放时间 + 0.5；0 与缺省等价，不伪造
                  notes.push(
                    "\{tag}.time=0 在官方插件中等价于缺省（加载时刻+0.5s），v3 置空不伪造",
                  )
                  None
                } else {
                  Some(ms)
                }
              None => {
                losses.push({
                  field_path: "\{tag}.time",
                  reason: "time 非法（\{s}），置空",
                })
                None
              }
            }
          None => {
            losses.push({
              field_path: "\{tag}.time",
              reason: "time 非数值，置空",
            })
            None
          }
        }
      None => None
    }
    // ---- 颜色（CSS 串；可映射 hex 才进标准语义）----
    let color_raw : String? = match map.get("color") {
      Some(@jsonlib.Json::String(s)) => Some(s)
      _ => None
    }
    let color_argb : UInt32 = match color_raw {
      Some(s) =>
        match @common.parse_css_hex_color(s) {
          Some(c) =>
            if c == 0U {
              @common.ARTPLAYER_DEF_COLOR
            } else {
              c
            }
          None => {
            losses.push({
              field_path: "\{tag}.color",
              reason: "颜色串 \"\{s}\" 非 #RGB/#RRGGBB 形态（标准 color_argb 无法无损承载），原串保留于 artplayer.color",
            })
            @common.ARTPLAYER_DEF_COLOR
          }
        }
      None => @common.ARTPLAYER_DEF_COLOR
    }
    // ---- border / style → 高级渲染（v2 modeExtCheck 语义）----
    let has_border = match map.get("border") {
      Some(@jsonlib.Json::True) => true
      _ => false
    }
    let has_style = match map.get("style") {
      Some(@jsonlib.Json::Object(obj)) => obj.length() > 0
      _ => false
    }
    let is_advanced = has_border || has_style
    // ---- 语义体 ----
    let tags : Array[@v3.Tag] = []
    let content_body : @v3.DanmakuContent_Body = if is_advanced {
      // v2 modeExtCheck：extra.artplayer 存在 → 强制 Ext（Native + TAG_ADVANCED）
      tags.push(@v3.Tag::TAG_ADVANCED)
      @v3.DanmakuContent_Body::Native(utf8(text))
    } else {
      @v3.DanmakuContent_Body::Text(text)
    }
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      // ArtPlayer 条目无作者字段（v2 senderID=anonymous@domain）
      author: Some({ id: Some({ domain: @common.ARTPLAYER_PLATFORM, id: "anonymous", }), }),
      classification: Some({ tags, }),
      appearance: Some({
        placement: @common.mode_to_placement(mode),
        font: Some({
          size_px: None, // 条目无字号字段
          color_argb: Some(color_argb),
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: content_body, }),
      send_time: None,
    }
    let content_digest = @digest.semantic_digest(data_sem)
    let origin_danmaku_id = if has_stable_id {
      record_id
    } else {
      tracker.next_fallback_danmaku_id(content_digest)
    }
    let origin_id = @identity.origin_id_v1(
      @common.ARTPLAYER_PLATFORM,
      media_id=self.player_id,
      danmaku_id=origin_danmaku_id,
      author_id="anonymous",
    )
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(content_digest),
    })
    // ---- 扩展 ----
    let extensions : Array[@v3.ExtensionPayload] = []
    push_style_exts(extensions, map)
    extensions.push(
      ext(
        @common.ARTPLAYER_PLATFORM,
        @common.ARTPLAYER_EXT_EXTRA,
        @json_ext.jobj([("mode", @jsonlib.Json::number(mode.to_double()))]).stringify(),
      ),
    )
    match upgrade_tip_ext {
      Some(t) => extensions.push(t)
      None => ()
    }
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    {
      let _eff_fid : @v3.FidelitySummary? = Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      })
      let _default_fid : @v3.FidelitySummary? = match _eff_fid {
        Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC && ff.note is None => Some(ff)
        _ => Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC, note: None })
      }
      let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
        platform: @common.ARTPLAYER_PLATFORM,
        format: "artplayer.json",
        source_media: Some(source_media),
        adapter_id: ARTPLAYER_JSON_ID,
        adapter_version: ARTPLAYER_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if has_stable_id {
        Some({ domain: @common.ARTPLAYER_PLATFORM, id: record_id, })
      } else {
        None
      },
        source_author: None,
        fidelity: _rec_fid,
        imported_at_ms: None,
        extensions: extensions,
        platform_id: "",
      })
    }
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
  @progress.finish_import_batch()
  notes.push("格式无 weight 字段：v2 填默认 0，v3 不发 WeightSignal")
  {
    records,
    origins,
    origin_links: links,
    attachments: [
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
    ],
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")), }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas,
  }
}

///|
/// border / style 原样进 artplayer.style 扩展（v2 ExtraArtplayer：
/// `{"border":B,"style":{...}}`；border 存在而 style 缺省时 style 为空对象）
fn push_style_exts(
  extensions : Array[@v3.ExtensionPayload],
  map : Map[String, @jsonlib.Json],
) -> Unit {
  let border_json : @jsonlib.Json = match map.get("border") {
    Some(@jsonlib.Json::True) => @jsonlib.Json::boolean(true)
    Some(@jsonlib.Json::False) => @jsonlib.Json::boolean(false)
    _ => @jsonlib.Json::boolean(false)
  }
  let style_json : @jsonlib.Json = match map.get("style") {
    Some(@jsonlib.Json::Object(_) as o) => o
    _ => @jsonlib.Json::empty_object()
  }
  // 两者都没有（且无 border:true）时不挂空扩展，保持"无扩展"的原生形态
  let has_border_key = map.get("border") is Some(_)
  let has_style_key = map.get("style") is Some(_)
  if has_border_key || has_style_key {
    extensions.push(
      ext(
        @common.ARTPLAYER_PLATFORM,
        @common.ARTPLAYER_EXT_STYLE,
        @json_ext.jobj([("border", border_json), ("style", style_json)]).stringify(),
      ),
    )
  }
  match map.get("color") {
    Some(@jsonlib.Json::String(s)) =>
      extensions.push(
        ext(
          @common.ARTPLAYER_PLATFORM,
          @common.ARTPLAYER_EXT_COLOR,
          @json_ext.jobj([("color", @jsonlib.Json::string(s))]).stringify(),
        ),
      )
    _ => ()
  }
}

///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for ArtplayerJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///|
pub impl @adapter_api.DanmakuAdapter for ArtplayerJsonAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let media_id = @adapter_api.decode_media_id_import_option(
    @adapter_api.DanmakuAdapter::info(self).id,
    config,
  )
  let target = match media_id {
    Some(id) => ArtplayerJsonAdapter::with_media_id(id)
    None => self
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
