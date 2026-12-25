// 囧次元弹幕 JSON 导出 Transformer。
//
// 输出（官方 /api/bullet/searchForBulletComments 响应同构）：
//   {"dan_any":{client,impl,version,transformer,transformer_version,data},
//    "code":200,"message":"操作成功",
//    "data":[{"time":<秒>,"list":[{"my":<bool>,"content":"...","color":"#rrggbb"}]}]}
// 原生记录按 jcy.bullet.extra 回放 my/颜色字符串与未知键；
// 跨格式/恢复记录按统一 resolve_carrier_action 写内嵌载体
// （Embed 写 hex，Lossy 写 "lossy"，Pure 省略根与逐条 dan_any）。

///|
pub const JCY_JSON_TRANSFORMER_ID : String = "dan_any.transformer.jcy-json"

///|
pub struct JcyJsonTransformer {
  /// 无源记录或恢复记录的语义转换模式
  embed : @adapter_api.ExportEmbedPolicy
}

///|
pub fn JcyJsonTransformer::new() -> Self {
  { embed: @adapter_api.ExportEmbedPolicy::Embed, }
}

///|
pub fn JcyJsonTransformer::with_options(
  embed : @adapter_api.ExportEmbedPolicy,
) -> Self {
  { embed, }
}

///|
pub impl @adapter_api.DanmakuTransformer for JcyJsonTransformer with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  {
    id: JCY_JSON_TRANSFORMER_ID,
    version: JCY_ADAPTER_VERSION,
    platform: JCY_PLATFORM,
    carrier: "json",
    format_version: None,
    source: None,
  }
}

///|
fn record_text(d : @v3.Danmaku) -> String raise {
  match d.content {
    Some(c) =>
      match c.body {
        @v3.DanmakuContent_Body::Text(text) => text
        @v3.DanmakuContent_Body::Native(data) =>
          @utf8.decode(data.clamped_view())
        _ => ""
      }
    None => ""
  }
}

///|
fn record_color(d : @v3.Danmaku) -> (UInt32, UInt32?) {
  let mut color_argb : UInt32 = JCY_DEF_COLOR
  let mut opacity : UInt32? = None
  match d.appearance {
    Some(a) =>
      match a.font {
        Some(f) => {
          match f.color_argb {
            Some(c) => color_argb = c
            None => ()
          }
          opacity = f.opacity
        }
        None => ()
      }
    None => ()
  }
  (color_argb, opacity)
}

///|
priv struct BulletExtra {
  item : Map[String, @jsonlib.Json]
}

///|
fn read_bullet_extra(o : @v3.OriginRecord) -> BulletExtra? {
  for e in o.extensions {
    if e.payload_type == JCY_EXT_BULLET {
      let parsed : Result[BulletExtra?, Error] = Ok(
        match
          @jsonlib.parse(
            @utf8.decode(e.data.clamped_view()),
            preserve_number_repr=true,
          ) {
          @jsonlib.Json::Object(m) =>
            match m.get("item") {
              Some(@jsonlib.Json::Object(item)) => Some({ item, })
              _ => None
            }
          _ => None
        },
      ) catch {
        _ => Ok(None)
      }
      match parsed {
        Ok(Some(be)) => return Some(be)
        _ => ()
      }
    }
  }
  None
}

///|
/// 0xAARRGGBB → `#rrggbb`；alpha<255 时输出 `#aarrggbb`（官方颜色字符串）。
fn color_to_hex(c : UInt32) -> String {
  let digits = "0123456789abcdef"
  let mut out = "#"
  let shifts : Array[Int32] = if ((c >> 24) & 0xFFU) < 0xFFU {
    [28, 24, 20, 16, 12, 8, 4, 0]
  } else {
    [20, 16, 12, 8, 4, 0]
  }
  for shift in shifts {
    let nib = ((c >> shift) & 15U).reinterpret_as_int()
    out = out + digits[nib:nib + 1].to_owned()
  }
  out
}

///|
fn bullet_color_json(
  raw_item : Map[String, @jsonlib.Json],
  color_argb : UInt32,
  opacity : UInt32?,
) -> @jsonlib.Json {
  let eff = effective_color_argb(color_argb, opacity)
  match raw_item.get("color") {
    Some(@jsonlib.Json::String(raw)) =>
      match parse_hex_argb(raw) {
        Some(pair) =>
          if pair.0 == eff {
            @jsonlib.Json::string(raw)
          } else {
            @jsonlib.Json::string(color_to_hex(eff))
          }
        None => @jsonlib.Json::string(color_to_hex(eff))
      }
    _ => @jsonlib.Json::string(color_to_hex(eff))
  }
}

///|
fn bullet_my_json(raw_item : Map[String, @jsonlib.Json]) -> @jsonlib.Json {
  match raw_item.get("my") {
    Some(@jsonlib.Json::True) => @jsonlib.Json::boolean(true)
    _ => @jsonlib.Json::boolean(false)
  }
}

///|
/// 分片导出会话：状态由闭包捕获，每片最多处理 budget 条记录。
pub struct JcyJsonExportSession {
  step_fn : (Int32) -> @adapter_api.ExportStep raise
}

///|
pub fn JcyJsonExportSession::new(
  t : JcyJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> JcyJsonExportSession raise {
  JcyJsonExportSession::new_with_state(t, batch)
}

///|
fn JcyJsonExportSession::new_with_state(
  t : JcyJsonTransformer,
  batch : @v3.DanmakuBundle,
) -> JcyJsonExportSession raise {
  let origin_by_record = @dan_any.select_primary_origins(
    batch,
    JCY_PLATFORM,
    JCY_FORMAT,
  )
  let mut media_id = "0"
  let bullet_groups : Array[(Int64, Array[@jsonlib.Json])] = []
  let total = batch.records.length()
  let mut cursor = 0
  let finish = fn() -> Bytes raise {
    let root_pairs : Array[(String, @jsonlib.Json)] = []
    if t.embed != @adapter_api.ExportEmbedPolicy::Pure {
      let info = @dan_any.ClientInfo::for_transformer(
        JCY_JSON_TRANSFORMER_ID,
        JCY_ADAPTER_VERSION,
        media_id,
      )
      let info_fields : Array[(String, @jsonlib.Json)] = []
      for pair in info.fields() {
        info_fields.push((pair.0, @jsonlib.Json::string(pair.1)))
      }
      root_pairs.push((@dan_any.DAN_ANY_KEY, @json_ext.jobj(info_fields)))
    }
    root_pairs.push(("code", @jsonlib.Json::number(200.0)))
    root_pairs.push(("message", @jsonlib.Json::string("操作成功")))
    let group_json : Array[@jsonlib.Json] = []
    for (sec, list) in bullet_groups {
      group_json.push(
        @json_ext.jobj([
          ("time", @jsonlib.Json::number(sec.to_double())),
          ("list", @jsonlib.Json::array(list)),
        ]),
      )
    }
    root_pairs.push(("data", @jsonlib.Json::array(group_json)))
    utf8(@json_ext.jobj(root_pairs).stringify())
  }
  let step_fn = fn(budget : Int32) -> @adapter_api.ExportStep raise {
    let limit = if budget <= 0 {
      total
    } else if cursor + budget > total {
      total
    } else {
      cursor + budget
    }
    while cursor < limit {
      let r = batch.records[cursor]
      cursor = cursor + 1
      @progress.report_advance()
      let d = match r.data {
        Some(d) => d
        None => continue
      }
      let origin = origin_by_record.get(r.id)
      match origin {
        Some(o) =>
          match @json_ext.origin_source_media(batch.origin_metas, o) {
            Some(m) =>
              if media_id == "0" && m.media_id != "" {
                media_id = m.media_id
              }
            None => ()
          }
        None => ()
      }
      let kind = @dan_any.classify_origin_opt(
        batch.origin_metas,
        origin,
        JCY_PLATFORM,
        JCY_FORMAT,
      )
      let is_native = kind is @dan_any.OriginKind::Native
      let bullet_raw : Map[String, @jsonlib.Json]? = if is_native {
        match origin {
          Some(o) =>
            match read_bullet_extra(o) {
              Some(be) => Some(be.item)
              None => None
            }
          None => None
        }
      } else {
        None
      }
      let text = record_text(d)
      let (color_argb, opacity) = record_color(d)
      let position_ms = match d.time {
        Some(t) => t.position_ms
        None => 0U
      }
      let carrier = @dan_any.resolve_carrier_action(
        origin,
        kind,
        t.embed,
        metas=batch.origin_metas,
      )
      let item_map : Map[String, @jsonlib.Json] = Map([])
      match bullet_raw {
        Some(raw) =>
          for k in raw.keys() {
            if k != "my" &&
              k != "content" &&
              k != "color" &&
              k != @dan_any.DAN_ANY_KEY {
              item_map[k] = raw[k]
            }
          }
        None => ()
      }
      item_map["my"] = match bullet_raw {
        Some(raw) => bullet_my_json(raw)
        None => @jsonlib.Json::boolean(false)
      }
      item_map["content"] = @jsonlib.Json::string(text)
      item_map["color"] = match bullet_raw {
        Some(raw) => bullet_color_json(raw, color_argb, opacity)
        None =>
          @jsonlib.Json::string(
            color_to_hex(effective_color_argb(color_argb, opacity)),
          )
      }
      match carrier {
        @dan_any.CarrierAction::Embed =>
          item_map[@dan_any.DAN_ANY_KEY] = @jsonlib.Json::string(
            @dan_any.encode_embedded(r),
          )
        @dan_any.CarrierAction::Lossy =>
          item_map[@dan_any.DAN_ANY_KEY] = @jsonlib.Json::string(@dan_any.LOSSY)
        @dan_any.CarrierAction::Omit => ()
      }
      let item_json = @jsonlib.Json::object(item_map)
      let sec = position_ms.to_int64() / 1000L
      let mut placed = false
      for bucket in bullet_groups {
        if bucket.0 == sec {
          bucket.1.push(item_json)
          placed = true
          break
        }
      }
      if !placed {
        let list : Array[@jsonlib.Json] = [item_json]
        bullet_groups.push((sec, list))
      }
    }
    if cursor < total {
      return @adapter_api.ExportStep::Running(cursor, total)
    }
    @adapter_api.ExportStep::Done(finish())
  }
  { step_fn, }
}

///|
pub fn JcyJsonExportSession::step(
  self : JcyJsonExportSession,
  budget : Int32,
) -> @adapter_api.ExportStep raise {
  (self.step_fn)(budget)
}

///|
pub impl @adapter_api.DanmakuTransformer for JcyJsonTransformer with fn export_bytes(
  self,
  batch : @v3.DanmakuBundle,
) -> Bytes raise {
  let session = JcyJsonExportSession::new(self, batch)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}

///|
pub fn JcyJsonExportSession::new_with_config(
  t : JcyJsonTransformer,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> JcyJsonExportSession raise {
  let policy = @adapter_api.decode_embed_policy_export_option(
    @adapter_api.DanmakuTransformer::info(t).id,
    config,
  )
  let effective = match policy {
    Some(p) => JcyJsonTransformer::with_options(p)
    None => t
  }
  JcyJsonExportSession::new(effective, batch)
}

///|
pub impl @adapter_api.DanmakuTransformer for JcyJsonTransformer with fn export_bytes_with_config(
  self,
  batch : @v3.DanmakuBundle,
  config : Bytes,
) -> Bytes raise {
  let session = JcyJsonExportSession::new_with_config(self, batch, config)
  match session.step(0) {
    @adapter_api.ExportStep::Done(bytes) => bytes
    @adapter_api.ExportStep::Running(_, _) => Bytes::make(0, b'\x00')
  }
}
