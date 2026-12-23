// Non-JS target stubs for host JSON FFI (unused at runtime on native/wasm/wasm-gc).

pub struct JsVal {
  _dummy : Int
}

pub fn is_js_host() -> Bool {
  false
}

pub fn js_parse_json_utf8(_bytes : Bytes) -> JsVal {
  { _dummy: 0 }
}

pub fn js_parse_json_str(_s : String) -> JsVal {
  { _dummy: 0 }
}

pub fn js_is_nullish(_v : JsVal) -> Bool {
  true
}

pub fn js_is_array(_v : JsVal) -> Bool {
  false
}

pub fn js_is_object(_v : JsVal) -> Bool {
  false
}

pub fn js_arr_len(_v : JsVal) -> Int {
  0
}

pub fn js_arr_get(_v : JsVal, _i : Int) -> JsVal {
  { _dummy: 0 }
}

pub fn js_get(_v : JsVal, _key : String) -> JsVal {
  { _dummy: 0 }
}

pub fn js_str(_v : JsVal) -> String {
  ""
}

pub fn js_str_prop(_v : JsVal, _key : String) -> String {
  ""
}

pub fn js_int_prop(_v : JsVal, _key : String, fallback : Int) -> Int {
  fallback
}

pub fn js_f64_prop(_v : JsVal, _key : String, fallback : Double) -> Double {
  fallback
}

pub fn js_i64_str_prop(_v : JsVal, _key : String) -> String {
  ""
}

pub fn js_has_prop(_v : JsVal, _key : String) -> Bool {
  false
}

pub fn js_bool_prop(_v : JsVal, _key : String, fallback : Bool) -> Bool {
  fallback
}

pub fn js_i64_lo_prop(_v : JsVal, _key : String) -> Int {
  0
}

pub fn js_i64_hi_prop(_v : JsVal, _key : String) -> Int {
  0
}

pub fn js_f64(_v : JsVal, fallback : Double) -> Double {
  fallback
}

pub fn js_int(_v : JsVal, fallback : Int) -> Int {
  fallback
}

pub fn js_new_array(_n : Int) -> JsVal {
  { _dummy: 0 }
}

pub fn js_arr_set_record(
  _arr : JsVal,
  _idx : Int,
  _id : String,
  _pos_ms : Int,
  _placement : Int,
  _color_rgb : Int,
  _grad_end_rgb : Int,
  _like_count : Int,
  _font_size : Int,
  _opacity : Int,
  _send_time : Double,
  _author : String,
  _text : String,
  _source_tag : String,
  _flags : Int,
) -> Unit {
  ()
}

pub fn js_empty_array() -> JsVal {
  { _dummy: 0 }
}

pub fn js_arr_set(_arr : JsVal, _idx : Int, _val : JsVal) -> Unit {
  ()
}

pub fn js_pair(_a : JsVal, _b : String) -> JsVal {
  { _dummy: 0 }
}

pub fn js_pair_int(_a : JsVal, _b : Int) -> JsVal {
  { _dummy: 0 }
}

pub fn js_obj_keys(_v : JsVal) -> JsVal {
  { _dummy: 0 }
}

pub fn js_throw_error(_msg : String) -> Unit {
  ()
}
