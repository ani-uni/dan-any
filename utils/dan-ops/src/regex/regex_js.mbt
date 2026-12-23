// JS-target native RegExp FFI backend (keeps Thompson NFA on native/wasm/wasm-gc).

#external
priv type JsRegExp

pub struct Regex {
  priv match_re : JsRegExp
  priv replace_re : JsRegExp
}

extern "js" fn js_compile_regexp(pattern : String, flags : String) -> JsRegExp =
  #| (p, f) => { try { return new RegExp(p, f); } catch { return null; } }

extern "js" fn js_regexp_is_null(re : JsRegExp) -> Bool =
  #| (re) => re === null

extern "js" fn js_regexp_test(re : JsRegExp, text : String) -> Bool =
  #| (re, s) => re.test(s)

extern "js" fn js_regexp_replace_all(
  re : JsRegExp,
  text : String,
  replacement : String,
) -> String =
  #| (re, s, r) => s.replace(re, () => r)

extern "js" fn js_validate_and_normalize_pattern(pattern : String) -> String =
  #| (p) => {
  #|   let inClass = false;
  #|   for (let i = 0; i < p.length; i++) {
  #|     const c = p[i];
  #|     if (c === "\\") { i++; continue; }
  #|     if (inClass) { if (c === "]") inClass = false; continue; }
  #|     if (c === "[") { inClass = true; continue; }
  #|     if (c === "(" && p[i + 1] === "?") {
  #|       if (p[i + 2] !== ":") return "\0ERR:unsupported group syntax";
  #|     }
  #|   }
  #|   // Collapse simple redundant nested quantifiers like (a+)+ -> (a)+ to prevent catastrophic backtracking.
  #|   let norm = p;
  #|   for (let pass = 0; pass < 4; pass++) {
  #|     const next = norm.replace(/\((?:\?:)?([^()|\\[\]]+)[+*]\)[+*]/g, (_, inner) => "(?:" + inner + ")+");
  #|     if (next === norm) break;
  #|     norm = next;
  #|   }
  #|   return norm;
  #| }

pub fn compile(pattern : String, flags? : String = "") -> Result[Regex, String] {
  let mut ignore_case = false
  let mut dot_all = false
  for c in flags {
    match c {
      'i' => ignore_case = true
      's' => dot_all = true
      'm' | 'u' => ()
      _ => return Err("unsupported regex flag: \{c}")
    }
  }
  let norm = js_validate_and_normalize_pattern(pattern)
  if norm.has_prefix("\u{0000}ERR:") {
    return Err(norm[5:].to_owned())
  }
  let f = (if ignore_case { "i" } else { "" }) +
    (if dot_all { "s" } else { "" }) +
    "u"
  let match_re = js_compile_regexp(norm, f)
  if js_regexp_is_null(match_re) {
    return Err("invalid regex pattern")
  }
  let replace_re = js_compile_regexp(norm, f + "g")
  if js_regexp_is_null(replace_re) {
    return Err("invalid regex pattern")
  }
  Ok({ match_re, replace_re })
}

pub fn Regex::is_match(self : Regex, text : String) -> Bool {
  js_regexp_test(self.match_re, text)
}

pub fn Regex::replace_all(
  self : Regex,
  text : String,
  replacement : String,
) -> String {
  js_regexp_replace_all(self.replace_re, text, replacement)
}
