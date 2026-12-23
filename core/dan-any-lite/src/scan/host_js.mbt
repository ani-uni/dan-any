// JS-target host JSON & object FFI bridge (bypasses MoonBit @json DOM parsing).

#external
pub type JsVal

pub fn is_js_host() -> Bool {
  true
}

extern "js" fn js_parse_json_utf8_raw(bytes : Bytes) -> JsVal =
  #| (b) => { try { return JSON.parse((globalThis.__danAnyLiteDec ??= new TextDecoder()).decode(b)); } catch { return null; } }

extern "js" fn js_parse_json_str_raw(s : String) -> JsVal =
  #| (s) => { try { return JSON.parse(s); } catch { return null; } }

pub fn js_parse_json_utf8(bytes : Bytes) -> JsVal {
  js_parse_json_utf8_raw(bytes)
}

pub fn js_parse_json_str(s : String) -> JsVal {
  js_parse_json_str_raw(s)
}

pub extern "js" fn js_is_nullish(v : JsVal) -> Bool =
  #| (v) => v === null || v === undefined

pub extern "js" fn js_is_array(v : JsVal) -> Bool =
  #| (v) => Array.isArray(v)

pub extern "js" fn js_is_object(v : JsVal) -> Bool =
  #| (v) => v !== null && typeof v === "object" && !Array.isArray(v)

pub extern "js" fn js_arr_len(v : JsVal) -> Int =
  #| (v) => Array.isArray(v) ? v.length : 0

pub extern "js" fn js_arr_get(v : JsVal, i : Int) -> JsVal =
  #| (v, i) => v[i]

pub extern "js" fn js_get(v : JsVal, key : String) -> JsVal =
  #| (v, k) => (v !== null && typeof v === "object") ? v[k] : undefined

pub extern "js" fn js_str(v : JsVal) -> String =
  #| (v) => typeof v === "string" ? v : (v === null || v === undefined ? "" : String(v))

pub extern "js" fn js_str_prop(v : JsVal, key : String) -> String =
  #| (v, k) => { if (v === null || typeof v !== "object") return ""; const x = v[k]; return typeof x === "string" ? x : (x === null || x === undefined ? "" : String(x)); }

pub extern "js" fn js_int_prop(v : JsVal, key : String, fallback : Int) -> Int =
  #| (v, k, d) => { if (v === null || typeof v !== "object") return d; const x = v[k]; if (x === null || x === undefined || x === "") return d; const n = Number(x); return Number.isFinite(n) ? Math.trunc(n) : d; }

pub extern "js" fn js_f64_prop(v : JsVal, key : String, fallback : Double) -> Double =
  #| (v, k, d) => { if (v === null || typeof v !== "object") return d; const x = v[k]; if (x === null || x === undefined || x === "") return d; const n = Number(x); return Number.isFinite(n) ? n : d; }

pub extern "js" fn js_i64_str_prop(v : JsVal, key : String) -> String =
  #| (v, k) => { if (v === null || typeof v !== "object") return ""; const x = v[k]; if (x === null || x === undefined) return ""; return String(x); }

pub extern "js" fn js_has_prop(v : JsVal, key : String) -> Bool =
  #| (v, k) => v !== null && typeof v === "object" && v[k] !== undefined && v[k] !== null

pub extern "js" fn js_bool_prop(v : JsVal, key : String, fallback : Bool) -> Bool =
  #| (v, k, d) => { if (v === null || typeof v !== "object") return d; const x = v[k]; return x === undefined || x === null ? d : Boolean(x); }

pub extern "js" fn js_i64_lo_prop(v : JsVal, key : String) -> Int =
  #| (v, k) => { if (v === null || typeof v !== "object") return 0; const x = v[k]; if (typeof x === "bigint") return Number(x & 0xffffffffn) | 0; const n = Number(x); return Number.isFinite(n) ? (Math.trunc(n) | 0) : 0; }

pub extern "js" fn js_i64_hi_prop(v : JsVal, key : String) -> Int =
  #| (v, k) => { if (v === null || typeof v !== "object") return 0; const x = v[k]; if (typeof x === "bigint") return Number((x >> 32n) & 0xffffffffn) | 0; const n = Number(x); return Number.isFinite(n) ? (Math.floor(Math.trunc(n) / 4294967296) | 0) : 0; }

pub extern "js" fn js_f64(v : JsVal, fallback : Double) -> Double =
  #| (v, d) => { if (v === null || v === undefined || v === "") return d; const n = Number(v); return Number.isFinite(n) ? n : d; }

pub extern "js" fn js_int(v : JsVal, fallback : Int) -> Int =
  #| (v, d) => { if (v === null || v === undefined || v === "") return d; const n = Number(v); return Number.isFinite(n) ? Math.trunc(n) : d; }

pub extern "js" fn js_new_array(n : Int) -> JsVal =
  #| (n) => new Array(n)

pub extern "js" fn js_arr_set_record(
  arr : JsVal,
  idx : Int,
  id : String,
  pos_ms : Int,
  placement : Int,
  color_rgb : Int,
  grad_end_rgb : Int,
  like_count : Int,
  font_size : Int,
  opacity : Int,
  send_time : Double,
  author : String,
  text : String,
  source_tag : String,
  flags : Int,
) -> Unit =
  #| (arr, i, id, positionMs, placement, colorRgb, gradEndRgb, likeCount, fontSize, opacity, sendTime, author, text, sourceTag, flags) => {
  #|   arr[i] = { id, positionMs: positionMs >>> 0, placement, colorRgb: colorRgb >>> 0, gradEndRgb, likeCount, fontSize, opacity, sendTime, author, text, sourceTag, flags: flags >>> 0 };
  #| }

pub extern "js" fn js_empty_array() -> JsVal =
  #| () => []

pub extern "js" fn js_arr_set(arr : JsVal, idx : Int, val : JsVal) -> Unit =
  #| (arr, i, v) => { arr[i] = v; }

pub extern "js" fn js_pair(a : JsVal, b : String) -> JsVal =
  #| (a, b) => [a, b]

pub extern "js" fn js_pair_int(a : JsVal, b : Int) -> JsVal =
  #| (a, b) => [a, b]

pub extern "js" fn js_obj_keys(v : JsVal) -> JsVal =
  #| (v) => (v !== null && typeof v === "object") ? Object.keys(v) : []

pub extern "js" fn js_throw_error(msg : String) -> Unit =
  #| (m) => { throw new Error(m); }
