// JS-target fast-path direct exporters for high-frequency bili-xml & ddplay-json.

///|
extern "js" fn js_source_tags(records : @scan.JsVal) -> FixedArray[String] =
  #| (records) => {
  #|   const out = [];
  #|   if (!Array.isArray(records)) return out;
  #|   for (let i = 0; i < records.length; i++) {
  #|     const camel = records[i]?.sourceTag;
  #|     const t = camel ? camel : records[i]?.source_tag;
  #|     if (t === undefined || t === null) continue;
  #|     const s = String(t);
  #|     if (s.length > 0 && !out.includes(s)) out.push(s);
  #|   }
  #|   return out;
  #| }

///|
extern "js" fn js_records_contain_marker(
  records : @scan.JsVal,
  marker_prefix : String,
) -> Bool =
  #| (records, prefix) => {
  #|   if (!Array.isArray(records)) return false;
  #|   for (let i = 0; i < records.length; i++) {
  #|     const t = records[i]?.text;
  #|     if (typeof t === "string" && t.trimStart().startsWith(prefix)) return true;
  #|   }
  #|   return false;
  #| }

///|
extern "js" fn js_export_bili_xml_raw(
  records : @scan.JsVal,
  legacy_p8 : Bool,
  marker_text : String,
) -> Bytes =
  #| (records, legacyP8, markerText) => {
  #|   const srcN = Array.isArray(records) ? records.length : 0;
  #|   const marker = markerText ? { id: "dan_any:marker:lossy_export", positionMs: 0, placement: 1, colorRgb: 0xffffff, gradEndRgb: -1, likeCount: -1, fontSize: 1, opacity: 0, sendTime: 0, author: "", sourceTag: "", flags: 0, text: markerText } : null;
  #|   const n = srcN + (marker ? 1 : 0);
  #|   const escText = (s) => s.indexOf("&") === -1 && s.indexOf("<") === -1 && s.indexOf(">") === -1
  #|     ? s
  #|     : s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  #|   const escAttr = (s) => s.indexOf("&") === -1 && s.indexOf("<") === -1 && s.indexOf(">") === -1 && s.indexOf('"') === -1
  #|     ? s
  #|     : s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  #|   const chunks = new Array(n + 2);
  #|   chunks[0] = `<?xml version="1.0" encoding="UTF-8"?><i><chatserver>chat.bilibili.com</chatserver><chatid>0</chatid><mission>0</mission><maxlimit>${n}</maxlimit><state>0</state><real_name>0</real_name><source>k-v</source>`;
  #|   const tail = legacyP8 ? '">' : ',5">';
  #|   for (let i = 0; i < n; i++) {
  #|     const r = i < srcN ? records[i] : marker;
  #|     const ms = (r.positionMs >>> 0);
  #|     const sec = (ms / 1000) | 0;
  #|     const rem = ms - sec * 1000;
  #|     const remStr = rem < 10 ? "00" + rem : rem < 100 ? "0" + rem : "" + rem;
  #|     const p = r.placement;
  #|     const mode = p === 3 ? 5 : p === 4 ? 4 : p === 2 ? 6 : 1;
  #|     const fs = r.fontSize > 0 ? r.fontSize : 25;
  #|     const col = (r.colorRgb >>> 0) & 0xffffff;
  #|     const st = r.sendTime > 0 ? Math.trunc(r.sendTime) : 0;
  #|     const author = r.author ? escAttr(String(r.author)) : "0";
  #|     const id = r.id && r.id !== "0" ? escAttr(String(r.id)) : String(i + 1);
  #|     const text = r.text ? escText(String(r.text)) : "";
  #|     chunks[i + 1] = `<d p="${sec}.${remStr}00,${mode},${fs},${col},${st},0,${author},${id}${tail}${text}</d>`;
  #|   }
  #|   chunks[n + 1] = "</i>";
  #|   return (globalThis.__danAnyLiteEnc ??= new TextEncoder()).encode(chunks.join(""));
  #| }

///|
extern "js" fn js_export_ddplay_json_raw(
  records : @scan.JsVal,
  emit_v2 : Bool,
  marker_text : String,
) -> Bytes =
  #| (records, emitV2, markerText) => {
  #|   const srcN = Array.isArray(records) ? records.length : 0;
  #|   const marker = markerText ? { id: "dan_any:marker:lossy_export", positionMs: 0, placement: 1, colorRgb: 0xffffff, gradEndRgb: -1, likeCount: -1, fontSize: 1, opacity: 0, sendTime: 0, author: "", sourceTag: "", flags: 0, text: markerText } : null;
  #|   const n = srcN + (marker ? 1 : 0);
  #|   const chunks = new Array(n + 2);
  #|   chunks[0] = `{"count":${n},"comments":[`;
  #|   for (let i = 0; i < n; i++) {
  #|     const r = i < srcN ? records[i] : marker;
  #|     const ms = (r.positionMs >>> 0);
  #|     const sec = (ms / 1000) | 0;
  #|     const rem = ms - sec * 1000;
  #|     const remStr = rem < 10 ? "00" + rem : rem < 100 ? "0" + rem : "" + rem;
  #|     const p = r.placement;
  #|     const mode = p === 3 ? 5 : p === 4 ? 4 : p === 2 ? 6 : 1;
  #|     const col = (r.colorRgb >>> 0) & 0xffffff;
  #|     const authorRaw = r.author ? String(r.author).replace(/[,\r\n]/g, "") : "0";
  #|     const author = authorRaw.length > 0 ? authorRaw : "0";
  #|     const idStr = r.id ? String(r.id) : "";
  #|     const cid = /^[0-9]+$/.test(idStr) ? String(BigInt(idStr)) : String(i + 1);
  #|     const pStr = JSON.stringify(`${sec}.${remStr},${mode},${col},${author}`);
  #|     const v2 = emitV2 && r.gradEndRgb >= 0 ? `,"color_v2":"${col},${r.gradEndRgb & 0xffffff}"` : "";
  #|     const prefix = i === 0 ? "" : ",";
  #|     chunks[i + 1] = `${prefix}{"cid":${cid},"p":${pStr},"m":${JSON.stringify(r.text ?? "")}${v2}}`;
  #|   }
  #|   chunks[n + 1] = "]}";
  #|   return (globalThis.__danAnyLiteEnc ??= new TextEncoder()).encode(chunks.join(""));
  #| }

///|
pub fn export_js_records_fast(
  records_js : @scan.JsVal,
  target_adapter_id : String,
  opts : @model.LiteExportOptions,
) -> Bytes? {
  let src_tags = js_source_tags(records_js)
  let js_tags : Array[String] = []
  for i in 0..<src_tags.length() {
    js_tags.push(src_tags[i])
  }
  let marker = lossy_marker_text(
    target_adapter_id,
    @scan.js_arr_len(records_js),
    js_records_contain_marker(records_js, MARKER_TEXT_PREFIX),
    js_tags,
    opts,
  )
  match canonical_export_id(target_adapter_id) {
    "dan_any.adapter.bili-xml" =>
      Some(js_export_bili_xml_raw(records_js, opts.bili_xml_legacy_p8, marker))
    "dan_any.adapter.ddplay-json" =>
      Some(
        js_export_ddplay_json_raw(records_js, opts.ddplay_emit_color_v2, marker),
      )
    _ => None
  }
}
