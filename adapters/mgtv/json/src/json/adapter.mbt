// 芒果TV（MGTV / 芒果TV / hunantv / imgo）弹幕 JSON 适配器。
//
// v2 参照：git show main:src/adapters/mgtv.ts（MgtvAdapter / MgtvMetadata）。
// 字段语义与去向见 adapters/mgtv/common/src/sem/sem.mbt 头注释的字段去向总表
// （58 字段全表 + 与 v2 的有意差异 + 官方证据）。
//
// == 输入的三种 envelope（结构同构，同一 item 形态）==
// 1) CDN 60 秒分片：GET //{bullet-ali,bullet-ws}.hitv.com/{cdn_version}/{page}.json
// 2) 服务端分页：  GET //galaxy.bz.mgtv.com/cdn/opbarrage?vid&pid&cid&time&allowedRC=1
// 3) 备用服务端：  GET //galaxy.bz.mgtv.com/rdbarrage?vid&cid&time
// 三者均为 {"status":0,"msg":"..","seq":"..","data":{"next","interval","total"?,"items":[...]}}。
// **rdbarrage 的 item 没有 id/uuid/v2_up_count，用 `up` 代替 v2_up_count**（不是可空超集），
// 因此 item 字段全部按"可选"处理，缺失即不写入扩展，不伪造。
//
// == 保真 ==
// - 原始字节整块内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal 定位。
// - 全部原始标量字段进 mgtv.raw（含未建模者），颜色/背景/装饰/渲染/广告版式各有专用载荷
//   → EXACT_SEMANTIC（无 FieldLoss 时）。
// - 格式**无发送时间字段**：v2 填导入时刻属伪造，v3 不置 send_time（计划 §5.2）。
// - 格式**无 weight 概念**：v2 的 ceil(log2(n+1)) 是自造公式，v3 不生成 WeightSignal，
//   原始 v2_up_count 进 mgtv.signals（用户 2026-11-29 定案）。
// - `type` 分层映射到 Tag（v2 完全丢弃 36 个 type 值），原始值进 mgtv.raw.type。
// - 空文本弹幕跳过（validate_record 拒绝 EMPTY_TEXT）→ FieldLoss + 记录级 PARTIAL。
// - `id` 不解析为数字（实测 342/342 条 > 2^53，JSON number 精度已损）；只用 `ids` 串。
//
// == 反向转换器（§22/§23）==
// - item.dan_any="lossy" → AdapterError::LossyReimportRejected
// - item.dan_any=HEX（内嵌 DanmakuRecord，content_digest 复核通过）→ 无损还原
// - 无 dan_any 字段：原生路径

///|
pub const MGTV_JSON_ID : String = "dan_any.adapter.mgtv-json"

///|
const MGTV_ADAPTER_VERSION : String = "0.1.0"

///|
/// 芒果TV 弹幕 JSON 适配器
#derive(Eq)
pub struct MgtvJsonAdapter {
  /// 媒体标识（v2 MgtvAdapter 的 vid/cid 两参数合并为 "vid-cid"；
  /// 文件本身不携带，抓取时由调用方注入，缺省空串）
  media_id : String
}

///|
pub fn MgtvJsonAdapter::new() -> Self {
  { media_id: "", }
}

///|
/// 指定媒体编号——对齐 v2 `MgtvAdapter(json, vid, cid)` 入参，
/// 参与 origin_id_v1 的媒体身份材料。v2 要求 vid/cid 必须成对提供，
/// 此处合并为单一 media_id 串以匹配 v3 的 MediaIdentifier 形态（"vid-cid"）。
pub fn MgtvJsonAdapter::with_media_id(media_id : String) -> Self {
  { media_id, }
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
pub impl @adapter_api.DanmakuAdapter for MgtvJsonAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: MGTV_JSON_ID, version: MGTV_ADAPTER_VERSION, platform: "mgtv", carrier: "json", format_version: None, source: None, }
}

///|
/// 检测：根为 JSON 对象，根有 `status`，且 `data.items` 是数组。
///
/// 强签名依据：三种官方 envelope（opbarrage/rdbarrage/CDN 分片）都带 `status` 数字 +
/// `data.items` 数组；`getctlbarrage`（配置接口）虽有 status 但 data 无 items，
/// 因此不会误判。提示性判断，解析仍可能失败（返回 MalformedInput）。
pub impl @adapter_api.DanmakuAdapter for MgtvJsonAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !@json_ext.bytes_contains(bytes, "\"items\"") {
    return false
  }
  let result : Result[Bool, Error] = Ok(
    match @jsonlib.parse(bytes_to_string(bytes)) {
      @jsonlib.Json::Object(root) =>
        match root.get("data") {
          Some(@jsonlib.Json::Object(data)) =>
            match data.get("items") {
              Some(@jsonlib.Json::Array(_)) => is_status_present(root.get("status"))
              _ => false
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
/// status 必须存在且为数字（或非空字符串，兼容代理层）。
/// 官方 cdn/opbarrage 与 rdbarrage 响应都带 status；接受缺省会让
/// `{"data":{"items":[...]}}` 这种其它平台（leshi/hongguo）被误判成 MGTV。
fn is_status_present(jv : @jsonlib.Json?) -> Bool {
  match jv {
    Some(@jsonlib.Json::Number(_, ..)) => true
    Some(@jsonlib.Json::String(s)) => s != ""
    _ => false
  }
}

///|
/// 扩展载荷构建
fn ext(platform : String, payload_type : String, data : String) -> @v3.ExtensionPayload {
  { platform, payload_type, version: 1U, data: utf8(data), }
}

///|
/// JSON 数值 → Int64（容忍数值与数字字符串；芒果官方为 number）
fn json_to_int64(jv : @jsonlib.Json?) -> Int64? {
  match jv {
    Some(@jsonlib.Json::Number(n, ..)) =>
      if n >= -9.2233720368547758e18 && n <= 9.2233720368547758e18 {
        Some(n.to_int64())
      } else {
        None
      }
    Some(@jsonlib.Json::String(s)) => @sem.parse_int64_str(s)
    _ => None
  }
}

///|
/// 必填数字字段（缺失 → 记 FieldLoss 并返回 None，由调用方决定跳过还是置空）
fn jint_opt(m : Map[String, @jsonlib.Json], key : String) -> Int? {
  match json_to_int64(m.get(key)) {
    Some(v) => Some(v.to_int())
    None => None
  }
}

///|
/// 可选字符串字段（缺失/非字符串 → None）
fn jstr_opt(m : Map[String, @jsonlib.Json], key : String) -> String? {
  match m.get(key) {
    Some(@jsonlib.Json::String(s)) => Some(s)
    _ => None
  }
}

///|
/// 原样透传一个 JSON 值进扩展（数值/字符串/布尔/对象都保留）
fn jraw(m : Map[String, @jsonlib.Json], key : String) -> @jsonlib.Json? {
  m.get(key)
}

///|
/// 三通道读取（缺任一分量 → None）
fn read_rgb(jv : @jsonlib.Json?) -> (Int, Int, Int)? {
  match jv {
    Some(@jsonlib.Json::Object(o)) => {
      let r = json_to_int64(o.get("r"))
      let g = json_to_int64(o.get("g"))
      let b = json_to_int64(o.get("b"))
      match (r, g, b) {
        (Some(r), Some(g), Some(b)) => Some((r.to_int(), g.to_int(), b.to_int()))
        _ => None
      }
    }
    _ => None
  }
}

///|
/// 记录级可选装饰字段收集器（空值不写出）
fn decor_add(
  pairs : Array[(String, @jsonlib.Json)],
  key : String,
  jv : @jsonlib.Json?,
) -> Unit {
  match jv {
    Some(v) => pairs.push((key, v))
    None => ()
  }
}

///|
/// 记录级字符串装饰字段（空串不写出）
fn decor_add_str(
  pairs : Array[(String, @jsonlib.Json)],
  key : String,
  v : String?,
) -> Unit {
  match v {
    Some(s) =>
      if s != "" {
        pairs.push((key, @jsonlib.Json::string(s)))
      }
    None => ()
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for MgtvJsonAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.ImportBatch raise {
  let root = @jsonlib.parse(bytes_to_string(bytes))
  let root_map = match root {
    @jsonlib.Json::Object(m) => m
    _ => raise @adapter_api.AdapterError::UnsupportedFormat
  }
  let data_map = match root_map.get("data") {
    Some(@jsonlib.Json::Object(m)) => m
    _ => raise @adapter_api.AdapterError::MalformedInput("缺少 data 对象（非芒果TV弹幕 JSON）")
  }
  let items = match data_map.get("items") {
    Some(@jsonlib.Json::Array(arr)) => arr
    _ => raise @adapter_api.AdapterError::MalformedInput("缺少 data.items 数组")
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "time 单位为毫秒（官方 Web 分页 next/1e3、发送 currentTime()*1e3；Android div-long p1,0x3e8）→ position_ms 整数直取",
  )
  notes.push(
    "格式无发送时间字段：v2 会填导入时刻，v3 不伪造 send_time（计划 §5.2）",
  )
  notes.push(
    "格式无 weight 概念：v2 的 ceil(log2(v2_up_count+1)) 压到 1..10 是自造公式，v3 不生成 WeightSignal，原始计数进 mgtv.signals（用户 2026-11-29 定案）",
  )
  notes.push(
    "type 是独立内容分类枚举（36 个值），不是位置：v3 分层映射到 TAG_INTERACTIVE/TAG_ADVANCED 并保留原始值（v2 完全丢弃）",
  )
  // ---- 版本/产物标记（根级 danuni = v1/v2 升级产物；根级 dan_any = v3 产物）----
  let mut upgrade_tip_ext : @v3.ExtensionPayload? = None
  match root_map.get("dan_any") {
    Some(@jsonlib.Json::Object(_)) =>
      notes.push("检测到 dan_any 产物标记（根级 dan_any 键）：不改变导入行为")
    _ => ()
  }
  match root_map.get("danuni") {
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
      let tip_json = @json_ext.jobj([
        ("meassage", @jsonlib.Json::string(tip_message)),
        ("version", @jsonlib.Json::string(tip_version)),
        ("data", @jsonlib.Json::string(tip_data)),
      ])
      notes.push(
        "检测到 v1/v2 版本标记（danuni tip）：version=\{tip_version} data=\{tip_data}；运行时检出有损的记录反向导出将带显式有损标记",
      )
      upgrade_tip_ext = Some(
        ext("danuni", @sem.MGTV_UPGRADE_TIP_TYPE, tip_json.stringify()),
      )
    }
    _ => ()
  }
  // ---- 媒体标识（文件不携带，来自适配器配置）----
  let source_media : @v3.MediaIdentifier = {
    platform: @sem.MGTV_PLATFORM,
    media_id: self.media_id,
  }
  // ---- 段级文档元数据 ----
  let doc_fields : Array[(String, @jsonlib.Json)] = []
  for key in ["status", "msg", "seq", "next", "interval", "total"] {
    match jraw(root_map, key) {
      Some(v) => doc_fields.push((key, v))
      None => {
        match jraw(data_map, key) {
          Some(v) => doc_fields.push((key, v))
          None => ()
        }
      }
    }
  }
  let doc_ext : @v3.ExtensionPayload = ext(
    @sem.MGTV_PLATFORM,
    @sem.MGTV_EXT_DOC,
    @json_ext.jobj(doc_fields).stringify(),
  )
  // total 与实际条数不符仅 note（v2 不读 total）
  match json_to_int64(data_map.get("total")) {
    Some(v) =>
      if v.to_int() != items.length() {
        notes.push(
          "data.total=\{v} 与 items 实际条数 \{items.length()} 不一致（v3 仅记 note，不截断）",
        )
      }
    None => ()
  }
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
    // ---- 平台稳定 ID：只用 ids 串（id 数字 > 2^53 已损精度）----
    // 数字形态的 ids（形态不符的畸形数据）转成十进制串沿用——它本来就是 ID，
    // 不该因为带错类型就整条丢掉来源身份；非数字非字符串才放弃（回落 raw）。
    let ids_str = match jstr_opt(map, "ids") {
      Some(s) => s
      None =>
        match json_to_int64(map.get("ids")) {
          Some(v) => v.to_string()
          None => ""
        }
    }
    let record_id = if ids_str == "" {
      idp.new_record_id()
    } else {
      ids_str
    }
    // ---- 作者 ----
    let uid_str = match json_to_int64(map.get("uid")) {
      Some(v) => v.to_string()
      None => ""
    }
    let author_id_str = if uid_str == "" || uid_str == "0" {
      "anonymous"
    } else {
      uid_str
    }
    // 作者显示名（uname）：v3 Author 只有 id（proto/dan_any/v3/danmaku.proto:35-37），
    // 不承载昵称；uname/avatar 等社交字段原样进 mgtv.raw，可完整往返。
    let origin_id = @identity.origin_id_v1(
      @sem.MGTV_PLATFORM,
      media_id=self.media_id,
      danmaku_id=ids_str,
      author_id=author_id_str,
    )
    // ---- 基础扩展（每条记录都带文档元数据 + 升级标记）----
    let base_extensions : Array[@v3.ExtensionPayload] = []
    base_extensions.push(doc_ext)
    match upgrade_tip_ext {
      Some(t) => base_extensions.push(t)
      None => ()
    }
    // ---- 反向转换器：dan_any 内嵌载体分发 ----
    let dan_any_str = match map.get(@sem.MGTV_DAN_ANY_FIELD) {
      Some(@jsonlib.Json::String(s)) => s
      Some(_) =>
        raise @adapter_api.AdapterError::MalformedInput(
          "mgtv \{tag} dan_any 字段非字符串（dan-any 内嵌载体已损坏）",
        )
      None => ""
    }
    match @sem.decode_dan_any(dan_any_str) {
      @sem.DanAnyDecodeResult::Lossy =>
        raise @adapter_api.AdapterError::LossyReimportRejected(
          "mgtv \{tag} 有损转换产物不允许反向还原（ids=\{ids_str}）",
        )
      @sem.DanAnyDecodeResult::Invalid(reason) =>
        raise @adapter_api.AdapterError::MalformedInput("mgtv \{tag} \{reason}")
      @sem.DanAnyDecodeResult::Restored(restored) => {
        // 无损还原：内嵌记录为权威（id/语义/digest 全取内嵌值）
        records.push(restored)
        let extensions_0 = restore_origin_extensions(
          map,
          ids_str != "",
          uid_str != "" && uid_str != "0",
          base_extensions,
        )
        // 打上"语义来自内嵌载体"标记：导出侧据此继续写 dan_any，
        // 否则二次导出会从 mgtv.raw 的（可能缺失的）type 回退成 0，
        // 把 TAG_ADVANCED/Native 降级成普通文本。
        let extensions : Array[@v3.ExtensionPayload] = []
        for e in extensions_0 {
          extensions.push(e)
        }
        extensions.push(
          ext(
            @sem.MGTV_PLATFORM,
            @sem.MGTV_EXT_RESTORED,
            @json_ext.jobj([("carrier", @jsonlib.Json::string(@sem.MGTV_DAN_ANY_FIELD))])
              .stringify(),
          ),
        )
        if ids_str != "" {
          extensions.push(@json_ext.make_platform_id_ext(@sem.MGTV_PLATFORM, ids_str))
        }
        origins.push({
          id: origin_id,
          platform: @sem.MGTV_PLATFORM,
          format: "mgtv.json",
          source_media: Some(source_media),
          source_danmaku: Some({ domain: @sem.MGTV_PLATFORM, id: ids_str, }),
          source_author: Some({ domain: @sem.MGTV_PLATFORM, id: author_id_str, }),
          adapter_id: MGTV_JSON_ID,
          adapter_version: MGTV_ADAPTER_VERSION,
          fidelity: Some({
            byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
            semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC,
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
    // ---- 内容（空文本跳过）----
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
    if content == "" {
      losses.push({
        field_path: "\{tag}.content",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），原始字节保留",
      })
      index += 1
      continue
    }
    // ---- 时间（已是毫秒）----
    let position_ms : UInt32? = match json_to_int64(map.get("time")) {
      Some(v) =>
        match @sem.time_ms_to_position_ms(v) {
          Some(ms) => Some(ms)
          None => {
            losses.push({
              field_path: "\{tag}.time",
              reason: "time=\{v} 非法（负数或超出毫秒上限），时间置空",
            })
            None
          }
        }
      None => {
        losses.push({
          field_path: "\{tag}.time",
          reason: "time 缺失或非数字，时间置空（v2 静默当 0，v3 不伪造）",
        })
        None
      }
    }
    // ---- type 分层 ----
    let type_raw = match jint_opt(map, "type") {
      Some(v) => v
      None => 0 // 官方 NORMAL
    }
    let tags = @sem.type_to_tags(type_raw)
    let needs_native = @sem.type_needs_native(type_raw)
    // ---- 定位（v2_position）----
    let pos_raw : Int? = jint_opt(map, "v2_position")
    let placement = match pos_raw {
      Some(p) =>
        match @sem.position_to_placement(p) {
          Some(pl) => pl
          None => {
            losses.push({
              field_path: "\{tag}.v2_position",
              reason: "v2_position=\{p} 不在 0/1/2 范围内（v2 静默折叠为滚动，v3 置 UNSPECIFIED）",
            })
            @v3.PLACEMENT_UNSPECIFIED
          }
        }
      None => @v3.PLACEMENT_SCROLL_RTL // 官方缺省 = 滚动
    }
    // ---- 颜色（官方 al() 判据：color_right 三通道全 -1 = 纯色）----
    // 原始双端由 restore_origin_extensions 统一写入 mgtv.color，此处只算标准投影。
    let mut color_argb : UInt32? = None
    let mut gradient : @v3.TextGradient? = None
    match map.get("v2_color") {
      Some(@jsonlib.Json::Object(tc)) => {
        let left = read_rgb(tc.get("color_left"))
        let right = read_rgb(tc.get("color_right"))
        match left {
          Some(l) => {
            let (lr, lg, lb) = l
            match @sem.rgb_to_color(lr, lg, lb) {
              Some(c) => color_argb = Some(c)
              None =>
                // 左端存在但含非法通道（-1 哨兵/越界）：不置 color_argb，记损失
                losses.push({
                  field_path: "\{tag}.v2_color.color_left",
                  reason: "color_left 三通道 rgb(\{lr},\{lg},\{lb}) 含非法值（-1/越界），不置 color_argb（原始值保留于 mgtv.color）",
                })
            }
            match right {
              Some(r) => {
                let (rr, rg, rb) = r
                if @sem.is_gradient(lr, lg, lb, rr, rg, rb) {
                  match (@sem.rgb_to_color(lr, lg, lb), @sem.rgb_to_color(rr, rg, rb)) {
                    (Some(lc), Some(rc)) => gradient = Some(@color.gradient_two(lc, rc))
                    _ =>
                      // 官方判据是渐变，但端点含非法通道 → 标准渐变不可表达，必须记损失
                      losses.push({
                        field_path: "\{tag}.v2_color",
                        reason: "双色渐变（左 rgb(\{lr},\{lg},\{lb}) → 右 rgb(\{rr},\{rg},\{rb})）含非法通道，标准 TextGradient 不可表达（原始值保留于 mgtv.color）",
                      })
                  }
                }
              }
              None => ()
            }
          }
          None => {
            // 左端不可用：官方渲染用 CSS 默认色；v3 不置 color_argb（不伪造）
            losses.push({
              field_path: "\{tag}.v2_color.color_left",
              reason: "color_left 缺失或含非法通道（-1/越界），不置 color_argb",
            })
          }
        }
      }
      _ => ()
    }
    // ---- 语义体 ----
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None, })
        None => None
      },
      author: Some({
        id: Some({ domain: @sem.MGTV_PLATFORM, id: author_id_str, }),
      }),
      classification: Some({ tags, }),
      appearance: Some({
        placement,
        font: Some({
          // 格式无字号字段（官方字号完全来自用户设置：baseFontSize=24 × 缩放）
          size_px: None,
          color_argb,
          // 格式无透明度字段（官方整体透明度来自用户设置）
          opacity: None,
          gradient, bold: None,
        }),
      }),
      content: Some({
        body: if needs_native {
          // 特殊渲染类型：原文进 Native（自带渲染语义），TAG_ADVANCED 与之共存
          @v3.DanmakuContent_Body::Native(utf8(content))
        } else {
          @v3.DanmakuContent_Body::Text(content)
        },
      }),
      // 格式无发送时间字段——不伪造（计划 §5.2）
      send_time: None,
    }
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(@digest.semantic_digest(data_sem)),
    })
    // ---- 扩展 ----
    let extensions = restore_origin_extensions(
      map,
      ids_str != "",
      uid_str != "" && uid_str != "0",
      base_extensions,
    )
    if ids_str != "" {
      extensions.push(@json_ext.make_platform_id_ext(@sem.MGTV_PLATFORM, ids_str))
    }
    // records 与 origins 数量必须一一对应，故此处推入不依赖 losses 前缀判定
    let semantic_fidelity = if losses
      .iter()
      .any(l => l.field_path.has_prefix(tag + ".")) {
      @v3.FIDELITY_PARTIAL
    } else {
      @v3.FIDELITY_EXACT_SEMANTIC
    }
    origins.push({
      id: origin_id,
      platform: @sem.MGTV_PLATFORM,
      format: "mgtv.json",
      source_media: Some(source_media),
      source_danmaku: Some({ domain: @sem.MGTV_PLATFORM, id: ids_str, }),
      source_author: Some({ domain: @sem.MGTV_PLATFORM, id: author_id_str, }),
      adapter_id: MGTV_JSON_ID,
      adapter_version: MGTV_ADAPTER_VERSION,
      fidelity: Some({
        byte_fidelity: @v3.FIDELITY_EXACT_BYTE,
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
      { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes, },
    ],
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    dedupe_report: None
  }
}

///|
/// mgtv.decor 的（扩展键, 源字段）映射——导入侧收集与导出侧回放共用同一张表，
/// 避免两侧键名漂移。
fn decor_map() -> Array[(String, String)] {
  [
  ("theme_id", "themeId"),
  ("flag", "flag"),
  ("medal_id", "medalId"),
  ("medal_level", "medal_level"),
  ("badge_bg", "badgeBg"),
  ("badge_icon", "badgeIcon"),
  ("badge_title", "badgeTitle"),
  ("type_data", "typeData"),
  ("canvas_img", "canvasImg"),
  ("voice_url", "voice_url"),
  ]
}

///|
/// mgtv.render 的（扩展键, 源字段）映射
fn render_map() -> Array[(String, String)] {
  [
  ("hovering_seconds", "v2_hovering"),
  ("duration", "duration"),
  ("alpha", "alpha"),
  ("barrage_text_size", "barrageTextSize"),
  ]
}

///|
/// mgtv.ad_layout 的字段名（源字段名即扩展键名）
fn ad_keys() -> Array[String] {
  [
  "left",
  "top",
  "right",
  "bottom",
  "padding",
  "canScale",
  "adFirstDuration",
  "adFirstView",
  "adView",
  ]
}

///|
/// 构建 origin 扩展：原始字段原样保留（排除已单独建模的与 dan_any 载体）。
fn restore_origin_extensions(
  map : Map[String, @jsonlib.Json],
  ids_captured : Bool,
  uid_captured : Bool,
  base : Array[@v3.ExtensionPayload],
) -> Array[@v3.ExtensionPayload] {
  let out : Array[@v3.ExtensionPayload] = []
  for e in base {
    out.push(e)
  }
  // ---- 先算出各专用载荷**实际**会写出的键集合 ----
  // 顺序很重要：raw 兜底必须基于"专用载荷真的存了没"，不能基于字段名。
  // `v2_color: null` / 非字符串 `ids` / 非数值 `uid` 这类"存在但形态不符"的值，
  // 专用分支拿不到；若不回落到 raw 就永久丢失（静默丢字段）。
  // v2_color 是**顶层键**：专用载荷收下的是整个对象，raw 判定必须按顶层键，
  // 否则会把同一对象同时写进 mgtv.color 与 mgtv.raw（重复归属）。
  let color_keys : Array[String] = []
  match map.get("v2_color") {
    Some(@jsonlib.Json::Object(tc)) =>
      if tc.contains("color_left") || tc.contains("color_right") ||
        tc.contains("color_content") {
        color_keys.push("v2_color")
      }
    _ => ()
  }
  let bg_keys : Array[String] = []
  match map.get("v2_background") {
    Some(@jsonlib.Json::Object(_)) => bg_keys.push("v2_background")
    _ => ()
  }
  let signal_keys : Array[String] = []
  for key in ["v2_up_count", "up", "up_out", "isPraised"] {
    if map.contains(key) {
      signal_keys.push(key)
    }
  }
  // stored_in_payload 收到的是**源字段名**，这里也必须收集源字段名（pair.1），
  // 不能收集扩展键（pair.0）——否则 themeId/v2_hovering 等会同时进专用载荷与 raw。
  let decor_keys : Array[String] = []
  for pair in decor_map() {
    if map.contains(pair.1) {
      decor_keys.push(pair.1)
    }
  }
  let render_keys : Array[String] = []
  for pair in render_map() {
    if map.contains(pair.1) {
      render_keys.push(pair.1)
    }
  }
  let stored_ad_keys : Array[String] = []
  for key in ad_keys() {
    if map.contains(key) {
      stored_ad_keys.push(key)
    }
  }
  // ---- mgtv.raw：未被任何专用载荷实际收下的原始字段 ----
  let raw_pairs : Array[(String, @jsonlib.Json)] = []
  for key in map.keys() {
    if stored_in_payload(
      key,
      ids_captured,
      uid_captured,
      color_keys,
      bg_keys,
      signal_keys,
      decor_keys,
      render_keys,
      stored_ad_keys,
    ) {
      continue
    }
    match jraw(map, key) {
      Some(v) => raw_pairs.push((key, v))
      None => ()
    }
  }
  if raw_pairs.length() > 0 {
    out.push(
      ext(@sem.MGTV_PLATFORM, @sem.MGTV_EXT_RAW, @json_ext.jobj(raw_pairs).stringify()),
    )
  }
  // ---- mgtv.color：原始双端 + color_content ----
  let color_pairs : Array[(String, @jsonlib.Json)] = []
  match map.get("v2_color") {
    Some(@jsonlib.Json::Object(tc)) => {
      for key in ["color_left", "color_right", "color_content"] {
        match tc.get(key) {
          Some(v) => color_pairs.push((key, v))
          None => ()
        }
      }
    }
    _ => ()
  }
  if color_pairs.length() > 0 {
    out.push(
      ext(
        @sem.MGTV_PLATFORM,
        @sem.MGTV_EXT_COLOR,
        @json_ext.jobj(color_pairs).stringify(),
      ),
    )
  }
  // ---- mgtv.background ----
  match map.get("v2_background") {
    Some(@jsonlib.Json::Object(_)) => out.push(
      ext(
        @sem.MGTV_PLATFORM,
        @sem.MGTV_EXT_BACKGROUND,
        @json_ext.jobj([("v2_background", jraw(map, "v2_background").unwrap())])
          .stringify(),
      ),
    )
    _ => ()
  }
  // ---- mgtv.signals：原始热度信号（不生成 WeightSignal）----
  let signal_pairs : Array[(String, @jsonlib.Json)] = []
  for key in ["v2_up_count", "up", "up_out", "isPraised"] {
    match jraw(map, key) {
      Some(v) => signal_pairs.push((key, v))
      None => ()
    }
  }
  if signal_pairs.length() > 0 {
    out.push(
      ext(
        @sem.MGTV_PLATFORM,
        @sem.MGTV_EXT_SIGNALS,
        @json_ext.jobj(signal_pairs).stringify(),
      ),
    )
  }
  // ---- mgtv.decor：主题/勋章/徽章/特效（键映射见 DECOR_MAP，与上面的收集共用）----
  let decor_pairs : Array[(String, @jsonlib.Json)] = []
  for pair in decor_map() {
    decor_add(decor_pairs, pair.0, jraw(map, pair.1))
  }
  decor_add_str(
    decor_pairs,
    "theme_kind",
    Some(@sem.flag_to_theme_kind(match jint_opt(map, "flag") {
      Some(v) => v
      None => 0
    })),
  )
  // theme_kind 为空串时不写出（decor_add_str 已处理），但空数组整体跳过
  if decor_pairs.length() > 0 {
    out.push(
      ext(
        @sem.MGTV_PLATFORM,
        @sem.MGTV_EXT_DECOR,
        @json_ext.jobj(decor_pairs).stringify(),
      ),
    )
  }
  // ---- mgtv.render：时序提示（键映射见 RENDER_MAP）----
  let render_pairs : Array[(String, @jsonlib.Json)] = []
  for pair in render_map() {
    decor_add(render_pairs, pair.0, jraw(map, pair.1))
  }
  if render_pairs.length() > 0 {
    out.push(
      ext(
        @sem.MGTV_PLATFORM,
        @sem.MGTV_EXT_RENDER,
        @json_ext.jobj(render_pairs).stringify(),
      ),
    )
  }
  // ---- mgtv.ad_layout：广告弹幕版式（AD_KEYS）----
  let ad_pairs : Array[(String, @jsonlib.Json)] = []
  for key in ad_keys() {
    decor_add(ad_pairs, key, jraw(map, key))
  }
  if ad_pairs.length() > 0 {
    out.push(
      ext(
        @sem.MGTV_PLATFORM,
        @sem.MGTV_EXT_AD_LAYOUT,
        @json_ext.jobj(ad_pairs).stringify(),
      ),
    )
  }
  out
}

///|
/// 该键是否**已经真的**写进了某个专用扩展载荷。
///
/// 这是"能否跳过 mgtv.raw 兜底"的唯一依据，因此必须按**实际写入结果**判断，
/// 不能按字段名静态判断：`v2_color: null`、非字符串的 `ids`、非数值的 `uid`/`type`
/// 这类"存在但形态不符"的值，专用分支是拿不到的（Gson 序列化的 payload 与较弱的
/// rdbarrage item 都可能出现 null）。若按名字静态跳过，这些值就既不进标准字段
/// 也不进扩展 —— 属于"静默丢字段"。
///
/// 逐个载荷查 map 是否真的含该键，而不是 match 字段名。
fn stored_in_payload(
  key : String,
  ids_captured : Bool,
  uid_captured : Bool,
  color_keys : Array[String],
  bg_keys : Array[String],
  signal_keys : Array[String],
  decor_keys : Array[String],
  render_keys : Array[String],
  ad_keys : Array[String],
) -> Bool {
  // 载体与已进标准语义的字段（content/time 是文本与数值，形态不符时上游已记 FieldLoss）
  if key == "dan_any" || key == "content" || key == "time" {
    return true
  }
  // ids / uid 是否已被专用分支真正取到，由调用方按实际结果传入
  if key == "ids" {
    return ids_captured
  }
  if key == "uid" {
    return uid_captured
  }
  color_keys.contains(key) ||
  bg_keys.contains(key) ||
  signal_keys.contains(key) ||
  decor_keys.contains(key) ||
  render_keys.contains(key) ||
  ad_keys.contains(key)
}

///|
/// map 的键列表 → Array（Map::keys 返回 Iter）


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for MgtvJsonAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}


///| 逐 item 单遍解析能力。
pub fn MgtvJsonAdapter::streaming(self : MgtvJsonAdapter) -> @import_contract.StreamingAdapter {
  {
    carrier: fn() {
      @import_contract.CarrierSpec::JsonItems({
        array_keys: ["items"],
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
