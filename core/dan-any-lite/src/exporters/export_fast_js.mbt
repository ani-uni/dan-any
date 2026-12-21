// JS-target fast-path direct exporters for high-frequency bili-xml & ddplay-json.

extern "js" fn js_export_bili_xml_raw(records : @scan.JsVal, legacy_p8 : Bool) -> Bytes =
  #| (records, legacyP8) => {
  #|   const n = Array.isArray(records) ? records.length : 0;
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
  #|     const r = records[i];
  #|     const ms = (r.positionMs >>> 0);
  #|     const sec = (ms / 1000) | 0;
  #|     const rem = ms - sec * 1000;
  #|     const remStr = rem < 10 ? "00" + rem : rem < 100 ? "0" + rem : "" + rem;
  #|     const p = r.placement;
  #|     const mode = p === 4 || p === 5 || p === 6 ? p : 1;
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

extern "js" fn js_export_ddplay_json_raw(records : @scan.JsVal, emit_v2 : Bool) -> Bytes =
  #| (records, emitV2) => {
  #|   const n = Array.isArray(records) ? records.length : 0;
  #|   const chunks = new Array(n + 2);
  #|   chunks[0] = `{"count":${n},"comments":[`;
  #|   for (let i = 0; i < n; i++) {
  #|     const r = records[i];
  #|     const ms = (r.positionMs >>> 0);
  #|     const sec = (ms / 1000) | 0;
  #|     const rem = ms - sec * 1000;
  #|     const remStr = rem < 10 ? "00" + rem : rem < 100 ? "0" + rem : "" + rem;
  #|     const p = r.placement;
  #|     const mode = p === 4 || p === 5 || p === 6 ? p : 1;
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

pub fn export_js_records_fast(
  records_js : @scan.JsVal,
  target_adapter_id : String,
  opts : @model.LiteExportOptions,
) -> Bytes? {
  match canonical_export_id(target_adapter_id) {
    "dan_any.adapter.bili-xml" => Some(js_export_bili_xml_raw(records_js, opts.bili_xml_legacy_p8))
    "dan_any.adapter.ddplay-json" => Some(js_export_ddplay_json_raw(records_js, opts.ddplay_emit_color_v2))
    _ => None
  }
}
