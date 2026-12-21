// Animeko 本地 Room SQLite 数据库适配器（只读）。
//
// Animeko 没有弹幕导出功能，用户能拿到的唯一本地载体是 Room 库：
//   app-data/schemas/.../AniDatabase/29.json → danmaku 表 10 列
//     id / subjectId / episodeId / serviceId / presentationServiceId / senderId /
//     content_playTimeMillis / content_color / content_text / content_location
//   （v18 起列集稳定至 v29，已逐版 diff 确认）
//
// `presentationServiceId` 是 Animeko 唯一能表达「弹幕原属哪个平台」的列
// （DanmakuServiceId = Animeko/Baha/Bilibili/Dandanplay/Acfun/Tucao），
// 但它**不携带原平台的弹幕/作者 ID**，故只进扩展，不冒充 Author.domain。
//
// == SQLite 引擎 ==
// 用 prowk/moonsqlitefile@0.8.1：纯 MoonBit、零 FFI、`open_database(Bytes)`，
// native/js/wasm-gc 三目标均可用（已实测）。所有需要文件路径的引擎
// （moonsqlite / community-sqlite3 / daqing-sqlite）都会破「只吃 Bytes、不做 IO」契约。
//
// == WAL ==
// Animeko 的库默认 WAL 模式（文件头第 18/19 字节 = 2）。未 checkpoint 时最新弹幕
// 在 `-wal` 副文件里。`with_wal(wal_bytes)` 走 `open_wal_database(db, wal)` 读最新
// 已提交快照，WAL 字节作为第二个 BlobAttachment 内嵌；未提供且头部 =2 时记 note。
//
// == 保真 ==
// - 整库字节内嵌 BlobAttachment（EXACT_BYTE），记录级 Ordinal（rowid 序）。
// - 整行进 animeko.raw、来源列进 animeko.source → EXACT_SEMANTIC。
// - 空文本/非法 location/非法时间 → FieldLoss + 记录级 PARTIAL。
// - 无 transformer（Room 表有复合外键，产物无法被 Room 直接接受；导出不是目标）。

///|
pub const ANIMEKO_SQLITE_ID : String = "dan_any.adapter.animeko-sqlite"

///|
const ANIMEKO_SQLITE_ADAPTER_VERSION : String = "0.1.0"

///|
/// 前 16 字节是否为 SQLite 魔数（`SQLite format 3\0`）
fn has_sqlite_magic(bytes : Bytes) -> Bool {
  if bytes.length() < 16 {
    return false
  }
  let magic : Bytes = b"SQLite format 3\x00"
  for i in 0..<16 {
    if bytes[i] != magic[i] {
      return false
    }
  }
  true
}

///|
/// 整库解析预算（默认 100000 行对整库不够）
fn db_limits() -> @sqlite.Limits {
  {
    max_rows: 5000000,
    max_payload_bytes: 1073741824,
    max_pages: 5000000,
    max_depth: 64,
  }
}

///|
/// 打开数据库（可选 WAL 快照），把 prowk 错误转成 AdapterError
fn open_db(
  bytes : Bytes,
  wal : Bytes?,
) -> @sqlite.Database raise @adapter_api.AdapterError {
  if !has_sqlite_magic(bytes) {
    raise @adapter_api.AdapterError::MalformedInput(
      "前 16 字节不是 SQLite 魔数（不是 animeko.db）",
    )
  }
  let opened : Result[@sqlite.Database, Error] = try {
    Ok(match wal {
      Some(w) => @sqlite.open_wal_database(bytes, w, limits=db_limits())
      None => @sqlite.open_database(bytes, limits=db_limits())
    })
  } catch {
    @sqlite.SqliteError::Invalid(m) => Err(Failure("Invalid: " + m))
    @sqlite.SqliteError::Unsupported(m) => Err(Failure("Unsupported: " + m))
    @sqlite.SqliteError::LimitExceeded(m) => Err(Failure("LimitExceeded: " + m))
  }
  match opened {
    Ok(db) => db
    Err(Failure(msg)) =>
      raise @adapter_api.AdapterError::MalformedInput("SQLite 解析失败：\{msg}")
    Err(e) => raise @adapter_api.AdapterError::MalformedInput("SQLite 解析失败：\{e}")
  }
}

///|
/// 读 danmaku 表全部行
fn read_rows(
  db : @sqlite.Database,
) -> Array[@sqlite.Row] raise @adapter_api.AdapterError {
  let rows : Result[Array[@sqlite.Row], Error] = try {
    Ok(db.table_rows("danmaku"))
  } catch {
    @sqlite.SqliteError::Invalid(m) => Err(Failure("Invalid: " + m))
    @sqlite.SqliteError::Unsupported(m) => Err(Failure("Unsupported: " + m))
    @sqlite.SqliteError::LimitExceeded(m) => Err(Failure("LimitExceeded: " + m))
  }
  match rows {
    Ok(r) => r
    Err(Failure(msg)) =>
      raise @adapter_api.AdapterError::MalformedInput("读 danmaku 表失败：\{msg}")
    Err(e) => raise @adapter_api.AdapterError::MalformedInput("读 danmaku 表失败：\{e}")
  }
}

///| 流式游标：用 BTreeCursor 逐行吐出，页由 db.read_page 从有界缓存源读取。
///| 每次 next() 返回一行或 EOF；迭代器状态由游标持有，内存与表大小无关。
pub struct SqliteRowStream {
  db : @sqlite.Database
  cursor : @sqlite.BTreeCursor?
  mut done : Bool
}

pub fn SqliteRowStream::new(db : @sqlite.Database, root_page : Int) -> Self raise @adapter_api.AdapterError {
  let c : Result[@sqlite.BTreeCursor, Error] = try {
    Ok(db.scan_cursor(root_page, limit=db_limits().max_rows, max_total_payload_bytes=1073741824UL, table_only=true))
  } catch {
    @sqlite.SqliteError::Invalid(m) => Err(Failure("Invalid: " + m))
    @sqlite.SqliteError::Unsupported(m) => Err(Failure("Unsupported: " + m))
    @sqlite.SqliteError::LimitExceeded(m) => Err(Failure("LimitExceeded: " + m))
  }
  match c {
    Ok(cursor) => { db, cursor: Some(cursor), done: false }
    Err(Failure(msg)) => raise @adapter_api.AdapterError::MalformedInput("创建扫描游标失败：\{msg}")
    Err(e) => raise @adapter_api.AdapterError::MalformedInput("创建扫描游标失败：\{e}")
  }
}

///| 下一行；None 表示 EOF。
pub fn SqliteRowStream::next(self : SqliteRowStream) -> @sqlite.Row? raise @adapter_api.AdapterError {
  if self.done { return None }
  let cursor = match self.cursor {
    Some(c) => c
    None => { self.done = true; return None }
  }
  let keep = true
  while keep {
    let ev : Result[@sqlite.ScanEvent, Error] = try {
      Ok(cursor.next())
    } catch {
      @sqlite.SqliteError::Invalid(m) => Err(Failure("Invalid: " + m))
      @sqlite.SqliteError::Unsupported(m) => Err(Failure("Unsupported: " + m))
      @sqlite.SqliteError::LimitExceeded(m) => Err(Failure("LimitExceeded: " + m))
    }
    match ev {
      Err(Failure(msg)) => {
        self.done = true
        raise @adapter_api.AdapterError::MalformedInput("扫描失败：\{msg}")
      }
      Err(e) => {
        self.done = true
        raise @adapter_api.AdapterError::MalformedInput("扫描失败：\{e}")
      }
      Ok(@sqlite.ScanEvent::NeedPage(n)) => {
        let page : Result[Bytes, Error] = try {
          Ok(self.db.read_page(n))
        } catch {
          @sqlite.SqliteError::Invalid(m) => Err(Failure("Invalid: " + m))
          @sqlite.SqliteError::Unsupported(m) => Err(Failure("Unsupported: " + m))
          @sqlite.SqliteError::LimitExceeded(m) => Err(Failure("LimitExceeded: " + m))
        }
        match page {
          Ok(p) => {
            let pr : Result[Unit, Error] = try { cursor.provide_page(n, p); Ok(()) } catch { e => Err(e) }
            match pr {
              Err(_) => { self.done = true; return None }
              Ok(_) => ()
            }
          }
          Err(_) => { self.done = true; return None }
        }
      }
      Ok(@sqlite.ScanEvent::RecordReady(rec)) =>
        match rec.rowid {
          Some(rid) => return Some({ rowid: rid, values: rec.values, page_number: rec.page_number })
          None => () // 索引记录跳过
        }
      Ok(@sqlite.ScanEvent::ScanFinished(_)) => { self.done = true; return None }
    }
  }
  None
}

///|
fn utf8(s : String) -> Bytes {
  @utf8.encode(s)
}

///|
fn ext(payload_type : String, data : String) -> @v3.ExtensionPayload {
  {payload_type,data: utf8(data) }
}

///|
/// 整行 → JSON 对象（保列名与原始值形态；Null 列不写）
fn row_to_json(cols : Array[String], values : Array[@sqlite.Value]) -> String {
  let pairs : Array[(String, @jsonlib.Json)] = []
  for i, col in cols {
    if i >= values.length() {
      break
    }
    match values[i] {
      @sqlite.Value::Null => ()
      @sqlite.Value::Integer(n) =>
        pairs.push((col, @jsonlib.Json::number(n.to_double())))
      @sqlite.Value::Real(d) => pairs.push((col, @jsonlib.Json::number(d)))
      @sqlite.Value::Text(s) => pairs.push((col, @jsonlib.Json::string(s)))
      @sqlite.Value::Blob(b) =>
        pairs.push((col, @jsonlib.Json::string("<blob \{b.length()} bytes>")))
    }
  }
  @json_ext.jobj(pairs).stringify()
}

///|
/// Animeko 本地数据库适配器
#derive(Eq)
pub struct AnimekoSqliteAdapter {
  /// WAL 副文件字节（None = 只读主文件）
  wal : Bytes?
  /// 流式分批：起始行号（默认 0）
  row_offset : Int
  /// 流式分批：最大行数（默认 0 = 不限）
  row_limit : Int
}

///|
pub fn AnimekoSqliteAdapter::new() -> Self {
  { wal: None, row_offset: 0, row_limit: 0 }
}

///|
/// 提供 WAL 副文件 → 读最新已提交快照（WAL 字节同时内嵌为第二个附件）
pub fn AnimekoSqliteAdapter::with_wal(wal : Bytes) -> Self {
  { wal: Some(wal), row_offset: 0, row_limit: 0 }
}

///| 流式分批构造：只导入 [offset, offset+limit) 行。
pub fn AnimekoSqliteAdapter::with_row_range(wal : Bytes?, row_offset : Int, row_limit : Int) -> Self {
  { wal, row_offset, row_limit }
}

///|
/// 元信息
pub impl @adapter_api.DanmakuAdapter for AnimekoSqliteAdapter with fn info(
  self,
) -> @adapter_api.AdapterInfo {
  ignore(self)
  { id: ANIMEKO_SQLITE_ID, version: ANIMEKO_SQLITE_ADAPTER_VERSION, platform: "animeko", carrier: "sqlite", format_version: None, source: None }
}

///|
/// 检测：SQLite 魔数 + sqlite_master 里有 danmaku 表
pub impl @adapter_api.DanmakuAdapter for AnimekoSqliteAdapter with fn detect(
  self,
  bytes : Bytes,
) -> Bool {
  ignore(self)
  if !has_sqlite_magic(bytes) {
    return false
  }
  let db : Result[@sqlite.Database, Error] = try {
    Ok(@sqlite.open_database(bytes, limits=db_limits()))
  } catch {
    _ => Err(Failure("open failed"))
  }
  match db {
    Ok(d) => has_danmaku_table(d)
    Err(_) => false
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for AnimekoSqliteAdapter with fn import_bytes(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
) -> @v3.DanmakuBundle raise {
  let db = open_db(bytes, self.wal)
  let wal_header = db.header()
  let is_wal_mode = wal_header.write_version == 2 || wal_header.read_version == 2
  let ddl = match danmaku_ddl(db) {
    Some(s) => s
    None =>
      if is_wal_mode && self.wal == None {
        raise @adapter_api.AdapterError::MalformedInput(
          "找不到 danmaku 表：该库是 WAL 模式（文件头 write/read_version=2）且 schema/数据可能仍在未 checkpoint 的 -wal 副文件里 → 请用 AnimekoSqliteAdapter::with_wal 传入 -wal 字节",
        )
      } else {
        raise @adapter_api.AdapterError::MalformedInput(
          "sqlite_master 中找不到 danmaku 表（不是 Animeko 数据库？）",
        )
      }
  }
  let cols = ddl_columns(ddl)
  // 必需列齐全性检查（缺列 → 不猜）
  for need in required_columns() {
    let mut found = false
    for c in cols {
      if c == need {
        found = true
      }
    }
    if !found {
      raise @adapter_api.AdapterError::MalformedInput(
        "danmaku 表缺少必需列 \{need}（列集：\{cols.join(",")}）",
      )
    }
  }
  let mut rows = read_rows(db)
  if self.row_offset > 0 || self.row_limit > 0 {
    let start = self.row_offset
    let end = if self.row_limit > 0 {
      if start + self.row_limit < rows.length() { start + self.row_limit } else { rows.length() }
    } else {
      rows.length()
    }
    rows = if start < end && start < rows.length() { rows[start:end].to_owned() } else { [] }
  }
  let records : Array[@v3.DanmakuRecord] = []
  let origins : Array[@v3.OriginRecord] = []
  let origin_metas : Array[@v3.OriginMeta] = []
  let links : Array[@v3.OriginLink] = []
  let losses : Array[@v3.FieldLoss] = []
  let notes : Array[String] = []
  notes.push(
    "content_playTimeMillis 单位为毫秒（DanmakuContent.playTimeMillis）→ position_ms 整数直取",
  )
  notes.push(
    "content_color 是 RGB Int，渲染端 Color(0xFF000000 or color.toUInt()) → color_argb = 0xFF000000 | 低24位",
  )
  notes.push(
    "content_location NORMAL 走 FloatingDanmakuTrack（从右向左消失）→ PLACEMENT_SCROLL_RTL",
  )
  notes.push(
    "presentationServiceId 是 Animeko 唯一表达「弹幕原属哪个平台」的列，但它不携带原平台弹幕/作者 ID → 只进 animeko.source，不冒充 Author.domain",
  )
  notes.push(
    "格式无发送时间/字号/透明度/weight 列：不发 send_time/size_px/opacity/WeightSignal",
  )
  // WAL 事实
  let wal_used = self.wal != None
  if !wal_used && is_wal_mode {
    notes.push(
      "检测到 WAL 模式（文件头 write/read_version=2）但未提供 -wal 副文件：未 checkpoint 的最新弹幕不在本次导入内（请用 with_wal 传入）",
    )
  }
  let origin_tracker = @identity.DigestOriginTracker::new()
  let mut index = 0
  for row in rows {
    let tag = "[\{index}]"
    let losses_before = losses.length()
    let values = row.values
    // 列名 → 值（按 DDL 列序对齐存储序）
    let mut id_str = ""
    let mut subject_id : Int64 = 0L
    let mut episode_id : Int64 = 0L
    let mut service_id = ""
    let mut presentation = ""
    let mut sender = ""
    let mut playtime : Int64 = 0L
    let mut color : Int64 = 0L
    let mut text = ""
    let mut location = ""
    for i, col in cols {
      if i >= values.length() {
        break
      }
      match col {
        "id" =>
          match cell_text(values[i]) {
            Some(s) => id_str = s
            None => ()
          }
        "subjectId" =>
          match cell_int(values[i]) {
            Some(n) => subject_id = n
            None => ()
          }
        "episodeId" =>
          match cell_int(values[i]) {
            Some(n) => episode_id = n
            None => ()
          }
        "serviceId" =>
          match cell_text(values[i]) {
            Some(s) => service_id = s
            None => ()
          }
        "presentationServiceId" =>
          match cell_text(values[i]) {
            Some(s) => presentation = s
            None => ()
          }
        "senderId" =>
          match cell_text(values[i]) {
            Some(s) => sender = s
            None => ()
          }
        "content_playTimeMillis" =>
          match cell_int(values[i]) {
            Some(n) => playtime = n
            None => ()
          }
        "content_color" =>
          match cell_int(values[i]) {
            Some(n) => color = n
            None => ()
          }
        "content_text" =>
          match cell_text(values[i]) {
            Some(s) => text = s
            None => ()
          }
        "content_location" =>
          match cell_text(values[i]) {
            Some(s) => location = s
            None => ()
          }
        _ => ()
      }
    }
    // ---- 文本 ----
    if text.trim().to_owned() == "" {
      losses.push({
        field_path: "\{tag}.content_text",
        reason: "空文本弹幕已跳过（标准模型拒绝空内容），整库字节保留",
      })
      index += 1
      continue
    }
    // ---- location ----
    let placement = match @sem.location_to_placement(location) {
      Some(p) => p
      None => {
        losses.push({
          field_path: "\{tag}.content_location",
          reason: "content_location=\"\{location}\" 非法，已跳过该条",
        })
        index += 1
        continue
      }
    }
    // ---- 时间 ----
    let position_ms : UInt32? = match @sem.playtime_to_position_ms(playtime) {
      Some(ms) => Some(ms)
      None => {
        losses.push({
          field_path: "\{tag}.content_playTimeMillis",
          reason: "content_playTimeMillis=\{playtime} 非法，时间置空",
        })
        None
      }
    }
    // ---- 颜色 ----
    let color_argb : UInt32? = if @sem.is_legal_color(color) {
      Some(@sem.color_to_argb(color))
    } else {
      losses.push({
        field_path: "\{tag}.content_color",
        reason: "content_color=\{color} 越界，颜色置空",
      })
      None
    }
    // ---- 身份 ----
    let record_id = if id_str == "" {
      idp.new_record_id()
    } else {
      id_str
    }
    let author = if sender == "" { "anonymous" } else { sender }
    let media = @sem.subject_episode_media_id(subject_id, episode_id)
    // ---- 语义体 ----
    let data_sem : @v3.Danmaku = {
      time: match position_ms {
        Some(ms) => Some({ position_ms: ms, duration_ms: None })
        None => None
      },
      author: Some({ id: Some({ domain: @sem.ANIMEKO_PLATFORM, id: author }) }),
      classification: Some({ tags: [] }),
      appearance: Some({
        placement,
        font: Some({
          size_px: None,
          color_argb,
          opacity: None,
          gradient: None, bold: None,
        }),
      }),
      content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
      send_time: None,
    }
    let content_digest = @digest.semantic_digest(data_sem)
    records.push({
      id: record_id,
      data: Some(data_sem),
      content_digest: Some(content_digest),
    })
    let origin_danmaku_id = if id_str != "" {
      id_str
    } else {
      origin_tracker.next_fallback_danmaku_id(content_digest)
    }
    let origin_id = @identity.origin_id_v1(
      @sem.ANIMEKO_PLATFORM,
      media_id=media,
      danmaku_id=origin_danmaku_id,
      author_id=author,
    )
    let semantic_fidelity = if losses.length() > losses_before {
      @v3.Fidelity::FIDELITY_PARTIAL
    } else {
      @v3.Fidelity::FIDELITY_EXACT_SEMANTIC
    }
    let src_json = @json_ext.jobj([
      ("subjectId", @jsonlib.Json::number(subject_id.to_double())),
      ("episodeId", @jsonlib.Json::number(episode_id.to_double())),
      ("serviceId", @jsonlib.Json::string(service_id)),
      ("presentationServiceId", @jsonlib.Json::string(presentation)),
    ]).stringify()
    let extensions : Array[@v3.ExtensionPayload] = [
      ext(@sem.ANIMEKO_EXT_RAW, row_to_json(cols, values)),
      ext(@sem.ANIMEKO_EXT_SOURCE, src_json),
    ]
    if wal_used {
      extensions.push(
        ext(
          @sem.ANIMEKO_EXT_WAL,
          @json_ext.jobj([
            ("wal", @jsonlib.Json::boolean(true)),
          ]).stringify(),
        ),
      )
    }
    let _origin_pid = id_str
    {
      let _eff_fid : @v3.FidelitySummary? = Some({
        byte_fidelity: @v3.Fidelity::FIDELITY_EXACT_BYTE,
        semantic_fidelity,
        note: None,
      })
      let _default_fid : @v3.FidelitySummary? = match _eff_fid {
        Some(ff) if ff.semantic_fidelity == @v3.FIDELITY_EXACT_SEMANTIC && ff.note is None => Some(ff)
        _ => Some({ byte_fidelity: @v3.FIDELITY_EXACT_BYTE, semantic_fidelity: @v3.FIDELITY_EXACT_SEMANTIC, note: None })
      }
      let _meta_idx = @json_ext.intern_origin_meta(origin_metas, {
        platform: @sem.ANIMEKO_PLATFORM,
        format: "animeko.db",
        source_media: Some({ platform: @sem.ANIMEKO_PLATFORM, media_id: media }),
        adapter_id: ANIMEKO_SQLITE_ID,
        adapter_version: ANIMEKO_SQLITE_ADAPTER_VERSION,
        default_fidelity: _default_fid,
        extensions: [],
      })
      let _rec_fid = if _eff_fid == _default_fid { None } else { _eff_fid }
      origins.push({
        id: origin_id,
        meta_index: _meta_idx,
        source_danmaku: if id_str != "" {
        Some({ domain: @sem.ANIMEKO_PLATFORM, id: record_id })
      } else {
        None
      },
        source_author: Some({ domain: @sem.ANIMEKO_PLATFORM, id: author }),
        fidelity: _rec_fid,
        imported_at_ms: None,
        extensions: extensions,
        platform_id: _origin_pid,
      })
    }
    links.push({
      record_id: record_id,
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
  // ---- 附件：主文件 + 可选 WAL ----
  let attachments : Array[@v3.BlobAttachment] = [
    { sha256: Bytes::from_array(@crypto.sha256(bytes)), data: bytes },
  ]
  match self.wal {
    Some(w) =>
      attachments.push({
        sha256: Bytes::from_array(@crypto.sha256(w)),
        data: w,
      })
    None => ()
  }
  {
    records,
    origins,
    origin_links: links,
    attachments,
    preservation: Some({ field_losses: losses, note: Some(notes.join("\n")) }),
    weight_signals: [],
    relations: [],
    merge_groups: [],
    header: None,
    dedupe_report: None,
    origin_metas,
  }
}


///| 统一流式接口：所有 adapter 都以 parse_stream(self) 创建有状态会话。
pub impl @adapter_api.StreamParsable for AnimekoSqliteAdapter with fn new_stream(self) -> @adapter_api.ChunkAccumulatingStream {
  @adapter_api.ChunkAccumulatingStream::new(self)
}

///| 共享上下文的行→记录转换（流式与整块路径共用）。
pub struct SqliteImportContext {
  cols : Array[String]
  media : String
  wal_used : Bool
  is_wal_mode : Bool
  notes : Array[String]
  losses : Array[@v3.FieldLoss]
  records : Array[@v3.DanmakuRecord]
  origins : Array[@v3.OriginRecord]
  links : Array[@v3.OriginLink]
  row_base : Int
}

pub fn SqliteImportContext::new(db : @sqlite.Database, wal_used : Bool, is_wal_mode : Bool) -> Self {
  let ddl = match danmaku_ddl(db) {
    Some(s) => s
    None => ""
  }
  {
    cols: ddl_columns(ddl),
    media: "",
    wal_used,
    is_wal_mode,
    notes: [],
    losses: [],
    records: [],
    origins: [],
    links: [],
    row_base: 0,
  }
}



///| 载体特化流式导入：从已打开 DB 用游标逐行吐出小 DanmakuBundle。
///| 每行生成一条记录（与整块路径同一字段映射），回调后立即丢弃。
pub fn import_db_stream(
  db : @sqlite.Database,
  root_page : Int,
  wal_used : Bool,
  idp : &@identity.RecordIdProvider,
  emit : (@v3.DanmakuBundle) -> Unit,
) -> Unit raise @adapter_api.AdapterError {
  let ddl = match danmaku_ddl(db) {
    Some(s) => s
    None => raise @adapter_api.AdapterError::MalformedInput("流式：找不到 danmaku 表 DDL")
  }
  let cols = ddl_columns(ddl)
  let stream = SqliteRowStream::new(db, root_page)
  let origin_tracker = @identity.DigestOriginTracker::new()
  let mut index = 0
  while true {
    let row = stream.next()
    match row {
      None => break
      Some(r) => {
        // 复用整块路径的字段映射：用单行的合成 DB 行为不便，这里按列取值直接构造最小批次。
        let values = r.values
        let mut text = ""
        let mut playtime = 0L
        let mut color = 0L
        let mut location = ""
        let mut id_str = ""
        let mut author = ""
        let mut subject_id = 0L
        let mut episode_id = 0L
        for i, col in cols {
          if i >= values.length() { continue }
          match col {
            "content_text" =>
              match cell_text(values[i]) {
                Some(v) => text = v
                None => ()
              }
            "content_playTimeMillis" =>
              match cell_int(values[i]) {
                Some(v) => playtime = v
                None => ()
              }
            "content_color" =>
              match cell_int(values[i]) {
                Some(v) => color = v
                None => ()
              }
            "content_location" =>
              match cell_text(values[i]) {
                Some(v) => location = v
                None => ()
              }
            "id" =>
              match cell_text(values[i]) {
                Some(v) => id_str = v
                None => ()
              }
            "senderId" =>
              match cell_text(values[i]) {
                Some(v) => author = v
                None => ()
              }
            "subjectId" =>
              match cell_int(values[i]) {
                Some(v) => subject_id = v
                None => ()
              }
            "episodeId" =>
              match cell_int(values[i]) {
                Some(v) => episode_id = v
                None => ()
              }
            _ => ()
          }
        }
        if text == "" { index += 1; continue }
        let tag = "[\{index}]"
        let placement = match @sem.location_to_placement(location) {
          Some(p) => p
          None => @v3.Placement::PLACEMENT_SCROLL_RTL
        }
        let argb : UInt = (0xFF000000U | (color.to_uint() & 0x00FFFFFFU))
        let data_sem : @v3.Danmaku = {
          time: Some({ position_ms: playtime.to_uint(), duration_ms: None }),
          author: Some({ id: Some({ domain: @sem.ANIMEKO_PLATFORM, id: if author != "" { author } else { "anonymous" } }) }),
          classification: None,
          appearance: Some({
            placement,
            font: Some({ size_px: None, color_argb: Some(argb), opacity: None, bold: None, gradient: None }),
          }),
          content: Some({ body: @v3.DanmakuContent_Body::Text(text) }),
          send_time: None,
        }
        let rid = if id_str != "" { id_str } else { idp.new_record_id() }
        let media = @sem.subject_episode_media_id(subject_id, episode_id)
        let content_digest = @digest.semantic_digest(data_sem)
        let record : @v3.DanmakuRecord = { id: rid, data: Some(data_sem), content_digest: Some(content_digest) }
        let origin_danmaku_id = if id_str != "" {
          id_str
        } else {
          origin_tracker.next_fallback_danmaku_id(content_digest)
        }
        let origin_id = @identity.origin_id_v1(@sem.ANIMEKO_PLATFORM, media_id=media, danmaku_id=origin_danmaku_id, author_id=author)
        let batch : @v3.DanmakuBundle = {
          records: [record],
          origins: [{
            id: origin_id,
            meta_index: 0U,
            source_danmaku: if id_str != "" {
              Some({ domain: @sem.ANIMEKO_PLATFORM, id: rid })
            } else {
              None
            },
            source_author: None,
            fidelity: None,
            imported_at_ms: None,
            extensions: [
              ext(@sem.ANIMEKO_EXT_RAW, row_to_json(cols, values)),
              ext(@sem.ANIMEKO_EXT_SOURCE, @json_ext.jobj([
                ("subjectId", @jsonlib.Json::number(subject_id.to_double())),
                ("episodeId", @jsonlib.Json::number(episode_id.to_double())),
              ]).stringify()),
            ],
            platform_id: id_str,
          }],
          origin_links: [],
          attachments: [],
          preservation: None,
          weight_signals: [],
          relations: [],
          merge_groups: [],
          header: None,
          dedupe_report: None,
          origin_metas: [{
            platform: @sem.ANIMEKO_PLATFORM,
            format: "animeko.db",
            source_media: None,
            adapter_id: ANIMEKO_SQLITE_ID,
            adapter_version: ANIMEKO_SQLITE_ADAPTER_VERSION,
            default_fidelity: Some({ byte_fidelity: @v3.Fidelity::FIDELITY_PARTIAL, semantic_fidelity: @v3.Fidelity::FIDELITY_PARTIAL, note: Some("流式逐行路径") }),
            extensions: [],
          }],
        }
        ignore(tag)
        ignore(wal_used)
        emit(batch)
        index += 1
      }
    }
  }
}

///|
pub impl @adapter_api.DanmakuAdapter for AnimekoSqliteAdapter with fn import_bytes_with_config(
  self,
  bytes : Bytes,
  idp : &@identity.RecordIdProvider,
  config : Bytes,
) -> @v3.DanmakuBundle raise {
  let (wal, row_offset, row_limit) = @adapter_api.decode_sqlite_import_options(
    ANIMEKO_SQLITE_ID,
    config,
  )
  let target : AnimekoSqliteAdapter = {
    wal: match wal {
      Some(w) => Some(w)
      None => self.wal
    },
    row_offset: match row_offset {
      Some(o) => o.reinterpret_as_int()
      None => self.row_offset
    },
    row_limit: match row_limit {
      Some(l) => l.reinterpret_as_int()
      None => self.row_limit
    },
  }
  @adapter_api.DanmakuAdapter::import_bytes(target, bytes, idp)
}
