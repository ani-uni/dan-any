// JS-target native Map/String single-pass longest-match script converter (zero MoonBit Map/Array stdlib).

extern "js" fn js_convert_script(
  text : String,
  dir : Int,
  regional : Bool,
  custom_packed : String,
  bij_s : String,
  bij_t : String,
  extra_s2t_s : String,
  extra_s2t_t : String,
  extra_t2s_t : String,
  extra_t2s_s : String,
  ortho_s2t : String,
  ortho_t2s : String,
  reg_s2t : String,
  reg_t2s : String,
) -> String =
  #| (text, dir, regional, customPacked, bijS, bijT, exS2TS, exS2TT, exT2ST, exT2SS, orthoS2T, orthoT2S, regS2T, regT2S) => {
  #|   if (!text || dir === 0) return text;
  #|   const cache = (globalThis.__danAnyScCache ??= {});
  #|   const buildCharMap = (a1, b1, a2, b2) => {
  #|     const m = new Map();
  #|     const add = (l, r) => {
  #|       const la = Array.from(l), ra = Array.from(r);
  #|       const n = Math.min(la.length, ra.length);
  #|       for (let i = 0; i < n; i++) if (!m.has(la[i])) m.set(la[i], ra[i]);
  #|     };
  #|     add(a1, b1); add(a2, b2);
  #|     return m;
  #|   };
  #|   const buildPhraseIdx = (p1, p2) => {
  #|     const idx = new Map();
  #|     const seen = new Set();
  #|     const addPacked = (packed) => {
  #|       if (!packed) return;
  #|       for (const item of packed.split("|")) {
  #|         const eq = item.indexOf("=");
  #|         if (eq <= 0 || eq + 1 >= item.length) continue;
  #|         const from = item.slice(0, eq), to = item.slice(eq + 1);
  #|         if (seen.has(from)) continue;
  #|         seen.add(from);
  #|         const chars = Array.from(from);
  #|         let b = idx.get(chars[0]);
  #|         if (!b) { b = []; idx.set(chars[0], b); }
  #|         b.push([chars, to]);
  #|       }
  #|     };
  #|     addPacked(p1); addPacked(p2);
  #|     for (const b of idx.values()) b.sort((a, b2) => b2[0].length - a[0].length);
  #|     return idx;
  #|   };
  #|   const charMap = dir === 1
  #|     ? (cache.t2s ??= buildCharMap(bijT, bijS, exT2ST, exT2SS))
  #|     : (cache.s2t ??= buildCharMap(bijS, bijT, exS2TS, exS2TT));
  #|   const phraseKey = (dir === 1 ? "t2s_" : "s2t_") + (regional ? "r" : "o");
  #|   const phraseIdx = (cache[phraseKey] ??= dir === 1
  #|     ? buildPhraseIdx(regional ? regT2S : "", orthoT2S)
  #|     : buildPhraseIdx(regional ? regS2T : "", orthoS2T));
  #|   let customIdx = null;
  #|   if (customPacked) {
  #|     customIdx = new Map();
  #|     const seen = new Set();
  #|     for (const item of customPacked.split("\x01")) {
  #|       const sep = item.indexOf("\x00");
  #|       if (sep <= 0) continue;
  #|       const from = item.slice(0, sep), to = item.slice(sep + 1);
  #|       if (!from || from === to || seen.has(from)) continue;
  #|       seen.add(from);
  #|       const chars = Array.from(from);
  #|       let b = customIdx.get(chars[0]);
  #|       if (!b) { b = []; customIdx.set(chars[0], b); }
  #|       b.push([chars, to]);
  #|     }
  #|     for (const b of customIdx.values()) b.sort((a, b2) => b2[0].length - a[0].length);
  #|   }
  #|   const matchBucket = (src, pos, bucket) => {
  #|     const n = src.length;
  #|     for (let i = 0; i < bucket.length; i++) {
  #|       const entry = bucket[i], chars = entry[0], m = chars.length;
  #|       if (pos + m <= n) {
  #|         let j = 0;
  #|         while (j < m && src[pos + j] === chars[j]) j++;
  #|         if (j === m) return entry;
  #|       }
  #|     }
  #|     return null;
  #|   };
  #|   const src = Array.from(text);
  #|   const n = src.length;
  #|   let out = "";
  #|   let changed = false;
  #|   let i = 0;
  #|   while (i < n) {
  #|     const c = src[i];
  #|     let hit = null;
  #|     if (customIdx) {
  #|       const cb = customIdx.get(c);
  #|       if (cb) hit = matchBucket(src, i, cb);
  #|     }
  #|     if (!hit) {
  #|       const pb = phraseIdx.get(c);
  #|       if (pb) hit = matchBucket(src, i, pb);
  #|     }
  #|     if (hit) {
  #|       const m = hit[0].length, repl = hit[1];
  #|       out += repl;
  #|       changed = true;
  #|       i += m;
  #|     } else {
  #|       const mapped = charMap.get(c);
  #|       if (mapped !== undefined && mapped !== c) {
  #|         out += mapped;
  #|         changed = true;
  #|       } else {
  #|         out += c;
  #|       }
  #|       i++;
  #|     }
  #|   }
  #|   return changed ? out : text;
  #| }

fn pack_custom_entries_js(entries : Array[(String, String)]) -> String {
  if entries.length() == 0 {
    return ""
  }
  let mut out = ""
  for i in 0..<entries.length() {
    let (from, to) = entries[i]
    if from.length() > 0 && from != to {
      if out.length() > 0 {
        out = out + "\u{0001}"
      }
      out = out + from + "\u{0000}" + to
    }
  }
  out
}

///|
pub fn convert_text(
  text : String,
  direction : Direction,
  custom_entries? : Array[(String, String)] = [],
  regional? : Bool = false,
) -> String {
  let dir = match direction {
    Unspecified => return text
    ToSimplified => 1
    ToTraditional => 2
  }
  js_convert_script(
    text,
    dir,
    regional,
    pack_custom_entries_js(custom_entries),
    bij_simp,
    bij_trad,
    s2t_extra_simp,
    s2t_extra_trad,
    t2s_extra_trad,
    t2s_extra_simp,
    s2t_ortho_packed,
    t2s_ortho_packed,
    s2t_regional_packed,
    t2s_regional_packed,
  )
}

///|
pub fn to_simplified(
  text : String,
  custom_entries? : Array[(String, String)] = [],
  regional? : Bool = false,
) -> String {
  convert_text(
    text,
    ToSimplified,
    custom_entries=custom_entries,
    regional=regional,
  )
}

///|
pub fn to_traditional(
  text : String,
  custom_entries? : Array[(String, String)] = [],
  regional? : Bool = false,
) -> String {
  convert_text(
    text,
    ToTraditional,
    custom_entries=custom_entries,
    regional=regional,
  )
}
