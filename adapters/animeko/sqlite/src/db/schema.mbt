// animeko.db 的 schema 读取辅助。
//
// prowk 的 `table_rows` 返回**磁盘存储序**的值数组。对 `danmaku`（TEXT PRIMARY KEY，
// 普通 rowid 表）而言存储序 == DDL 列序，但硬编码列序会在 Room 加列时静默错位，
// 故从 sqlite_master 的 CREATE TABLE 解析列名，再按名取值。
//
// 判据：
// - 表名固定 `danmaku`（官方 DanmakuEntity @Entity(tableName = "danmaku")）
// - 必需列 10 个；缺任一 → 调用方报 MalformedInput（不猜）
// - 非 danmaku 表（subject_collection / kv_store 等）不读、不报错

///|
/// CREATE TABLE 的列名列表（按 DDL 顺序；跳过 PRIMARY/FOREIGN/UNIQUE/CHECK/CONSTRAINT 子句）
pub fn ddl_columns(sql : String) -> Array[String] {
  let out : Array[String] = []
  // 找第一个 '('
  let mut start = -1
  for i in 0..<sql.length() {
    if sql.get_char(i).unwrap_or('x') == '(' {
      start = i
      break
    }
  }
  if start < 0 {
    return out
  }
  // 按顶层逗号切分（尊重嵌套括号）
  let segments : Array[String] = []
  let mut depth = 0
  let mut seg_start = start + 1
  for i in start..<sql.length() {
    let c = sql.get_char(i).unwrap_or('x')
    if c == '(' {
      depth += 1
    } else if c == ')' {
      depth -= 1
      if depth == 0 {
        let seg = sql[seg_start:i].to_owned().trim().to_owned()
        if seg != "" {
          segments.push(seg)
        }
        break
      }
    } else if c == ',' && depth == 1 {
      segments.push(sql[seg_start:i].to_owned().trim().to_owned())
      seg_start = i + 1
    }
  }
  for seg in segments {
    let up = seg.to_upper()
    if up.has_prefix("PRIMARY") ||
      up.has_prefix("FOREIGN") ||
      up.has_prefix("UNIQUE") ||
      up.has_prefix("CHECK") ||
      up.has_prefix("CONSTRAINT") {
      continue
    }
    // 前导标识符：到第一个空白或 '(' 为止
    let mut end = seg.length()
    for i in 0..<seg.length() {
      let c = seg.get_char(i).unwrap_or('x')
      if c == ' ' || c == '(' || c == '\t' || c == '\n' || c == '\r' {
        end = i
        break
      }
    }
    out.push(seg[:end].to_owned())
  }
  out
}

///|
/// danmaku 表必需的 10 列（官方 Room schema v18–v29 恒定）
pub fn required_columns() -> Array[String] {
  [
    "id",
    "subjectId",
    "episodeId",
    "serviceId",
    "presentationServiceId",
    "senderId",
    "content_playTimeMillis",
    "content_color",
    "content_text",
    "content_location",
  ]
}

///|
/// 数据库里是否有 `danmaku` 表（读 sqlite_master）
///| danmaku 表的根页号（供流式游标使用）。
pub fn danmaku_root_page(db : @sqlite.Database) -> Int? {
  let entries : Result[Array[@sqlite.SchemaEntry], Error] = try {
    Ok(db.schema())
  } catch {
    _ => Err(Failure("schema read failed"))
  }
  match entries {
    Ok(list) => {
      for e in list {
        if e.object_type == "table" && e.name == "danmaku" {
          return Some(e.root_page)
        }
      }
      None
    }
    Err(_) => None
  }
}

pub fn has_danmaku_table(db : @sqlite.Database) -> Bool {
  let entries : Result[Array[@sqlite.SchemaEntry], Error] = try {
    Ok(db.schema())
  } catch {
    _ => Err(Failure("schema read failed"))
  }
  match entries {
    Ok(list) => {
      let mut found = false
      for e in list {
        if e.object_type == "table" && e.name == "danmaku" {
          found = true
        }
      }
      found
    }
    Err(_) => false
  }
}

///|
/// 取 danmaku 表的 CREATE TABLE 语句
pub fn danmaku_ddl(db : @sqlite.Database) -> String? {
  let entries : Result[Array[@sqlite.SchemaEntry], Error] = try {
    Ok(db.schema())
  } catch {
    _ => Err(Failure("schema read failed"))
  }
  match entries {
    Ok(list) => {
      let mut ddl : String? = None
      for e in list {
        if e.object_type == "table" && e.name == "danmaku" {
          ddl = e.sql
        }
      }
      ddl
    }
    Err(_) => None
  }
}

///|
/// 单元格 → 文本（Null/Blob → None）
pub fn cell_text(v : @sqlite.Value) -> String? {
  match v {
    @sqlite.Value::Text(s) => Some(s)
    _ => None
  }
}

///|
/// 单元格 → Int64（Integer → 值；Text → 十进制解析；Real → 截断）
pub fn cell_int(v : @sqlite.Value) -> Int64? {
  match v {
    @sqlite.Value::Integer(n) => Some(n)
    @sqlite.Value::Text(s) => @json_ext.parse_int64_str(s)
    @sqlite.Value::Real(d) => Some(d.to_int64())
    _ => None
  }
}
