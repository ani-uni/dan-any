// Auto-generated modular Lite descriptors for tree-shakeable `createLiteClient().use(...)`.
import * as liteMbt from "../../moonbit-dist/lite/api.js";
import {
  encodeLiteAnalyticsOptions,
  encodeLiteScriptConvertCustom,
  isLiteColumns,
  normalizeWatermarkInjectConfig,
  parseLiteAlignEstimates,
  parseLiteAnalyticsReport,
  parseLiteCurateReport,
  parseLiteProcessReport,
  parseLiteWatermarkReport,
  type LiteAdapterModule,
  type LiteAlignOptions,
  type LiteAnalyticsMethod,
  type LiteAnalyticsOptions,
  type LiteColumns,
  type LiteCurateOptions,
  type LiteDetectorModule,
  type LiteExporterModule,
  type LitePluginModule,
  type LiteProcessOptions,
  type LiteRecord,
  type LiteScriptConvertOptions,
  type LiteUseModule,
  type LiteWatermarkVerifyOptions,
} from "../../../npm-shared/src/lite.js";

function toRecs(input: readonly LiteRecord[] | LiteColumns): readonly LiteRecord[] {
  return isLiteColumns(input) ? input.toRecords() : input;
}

function toBatches(
  batches: readonly (readonly LiteRecord[] | LiteColumns)[],
): (readonly LiteRecord[])[] {
  return batches.map((b) => (isLiteColumns(b) ? b.toRecords() : b));
}

export const liteAdapterAiyifanJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.aiyifan-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_aiyifan_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_aiyifan_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterAiyifanJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.aiyifan-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_aiyifan_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterAnimekoJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.animeko-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_animeko_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_animeko_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterAnimekoJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.animeko-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_animeko_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterAnimekoSqlite: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.animeko-sqlite",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_animeko_sqlite(bytes, allowLossy) as LiteRecord[],
});
export const liteAdapterArtplayerJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.artplayer-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_artplayer_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_artplayer_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterArtplayerJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.artplayer-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_artplayer_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterBahaJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.baha-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_baha_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_baha_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterBahaJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.baha-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_baha_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterBiliJsonUp: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.bili-json-up",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_bili_json_up(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_bili_json_up_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteAdapterBiliPbBstar: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.bili-pb-bstar",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_bili_pb_bstar(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterBiliPbBstar: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.bili-pb-bstar",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_bili_pb_bstar(records, optsBytes) as Uint8Array,
});
export const liteAdapterBiliPbCommand: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.bili-pb-command",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_bili_pb_command(bytes, allowLossy) as LiteRecord[],
});
export const liteAdapterBiliPb: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.bili-pb",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_bili_pb(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterBiliPb: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.bili-pb",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_bili_pb(records, optsBytes) as Uint8Array,
});
export const liteAdapterBiliXml: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.bili-xml",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_bili_xml(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterBiliXml: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.bili-xml",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_bili_xml(records, optsBytes) as Uint8Array,
});
export const liteAdapterDanuniV2Json: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.danuni-v2-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_danuni_v2_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_danuni_v2_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterDanuniV2Json: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.danuni-v2-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_danuni_v2_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterDanuniV2Pb: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.danuni-v2-pb",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_danuni_v2_pb(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterDanuniV2Pb: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.danuni-v2-pb",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_danuni_v2_pb(records, optsBytes) as Uint8Array,
});
export const liteAdapterDanuniV3Bundle: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.danuni-v3-bundle",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_danuni_v3_bundle(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterDanuniV3Bundle: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.danuni-v3-bundle",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_danuni_v3_bundle(records, optsBytes) as Uint8Array,
});
export const liteAdapterDdplayJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.ddplay-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_ddplay_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_ddplay_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterDdplayJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.ddplay-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_ddplay_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterDplayerJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.dplayer-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_dplayer_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_dplayer_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterDplayerJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.dplayer-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_dplayer_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterHanjutvJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.hanjutv-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_hanjutv_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_hanjutv_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterHanjutvJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.hanjutv-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_hanjutv_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterHongguoJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.hongguo-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_hongguo_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_hongguo_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterHongguoJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.hongguo-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_hongguo_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterIqiyiPb: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.iqiyi-pb",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_iqiyi_pb(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterIqiyiPb: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.iqiyi-pb",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_iqiyi_pb(records, optsBytes) as Uint8Array,
});
export const liteAdapterIqiyiXml: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.iqiyi-xml",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_iqiyi_xml(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterIqiyiXml: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.iqiyi-xml",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_iqiyi_xml(records, optsBytes) as Uint8Array,
});
export const liteAdapterLeshiJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.leshi-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_leshi_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_leshi_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterLeshiJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.leshi-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_leshi_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterMaiduiduiJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.maiduidui-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_maiduidui_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_maiduidui_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterMaiduiduiJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.maiduidui-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_maiduidui_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterMgtvJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.mgtv-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_mgtv_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_mgtv_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterMgtvJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.mgtv-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_mgtv_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterMiguJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.migu-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_migu_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_migu_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterMiguJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.migu-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_migu_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterRenrenJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.renren-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_renren_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_renren_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterRenrenJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.renren-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_renren_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterSohuJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.sohu-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_sohu_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_sohu_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterSohuJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.sohu-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_sohu_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterTencentJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.tencent-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_tencent_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_tencent_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterTencentJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.tencent-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_tencent_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterTencentPb: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.tencent-pb",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_tencent_pb(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterTencentPb: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.tencent-pb",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_tencent_pb(records, optsBytes) as Uint8Array,
});
export const liteAdapterTucaoXml: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.tucao-xml",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_tucao_xml(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterTucaoXml: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.tucao-xml",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_tucao_xml(records, optsBytes) as Uint8Array,
});
export const liteAdapterVodJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.vod-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_vod_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_vod_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterVodJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.vod-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_vod_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterXiguaJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.xigua-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_xigua_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_xigua_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterXiguaJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.xigua-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_xigua_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterXiguaPb: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.xigua-pb",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_xigua_pb(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterXiguaPb: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.xigua-pb",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_xigua_pb(records, optsBytes) as Uint8Array,
});
export const liteAdapterYoukuJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.youku-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_youku_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_youku_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterYoukuJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.youku-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_youku_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterGenericAss: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.generic-ass",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_generic_ass(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterGenericAss: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.generic-ass",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_generic_ass(records, optsBytes) as Uint8Array,
});
export const liteAdapterGenericDelimited: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.generic-delimited",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_generic_delimited(bytes, allowLossy) as LiteRecord[],
});
export const liteExporterGenericDelimited: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.generic-delimited",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_generic_delimited(records, optsBytes) as Uint8Array,
});
export const liteAdapterLanercJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.lanerc-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_lanerc_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_lanerc_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterLanercJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.lanerc-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_lanerc_json(records, optsBytes) as Uint8Array,
});
export const liteAdapter5dmJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.5dm-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_5dm_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_5dm_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporter5dmJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.5dm-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_5dm_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterJiongciyuanJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.jiongciyuan-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_jiongciyuan_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_jiongciyuan_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterJiongciyuanJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.jiongciyuan-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_jiongciyuan_json(records, optsBytes) as Uint8Array,
});
export const liteAdapterDongmanguoJson: LiteAdapterModule = /*@__PURE__*/ Object.freeze({
  kind: "adapter",
  id: "dan_any.adapter.dongmanguo-json",
  importBytes: (bytes, allowLossy) => liteMbt.js_lite_adapter_dongmanguo_json(bytes, allowLossy) as LiteRecord[],
  importObject: (parsed, allowLossy) => liteMbt.js_lite_adapter_dongmanguo_json_obj(parsed, allowLossy) as LiteRecord[],
});
export const liteExporterDongmanguoJson: LiteExporterModule = /*@__PURE__*/ Object.freeze({
  kind: "exporter",
  id: "dan_any.adapter.dongmanguo-json",
  exportRecords: (records, optsBytes) => liteMbt.js_lite_exporter_dongmanguo_json(records, optsBytes) as Uint8Array,
});

export const liteDetector: LiteDetectorModule = /*@__PURE__*/ Object.freeze({
  kind: "detector",
  detect: (bytes, filename, contentType) => {
    const id = liteMbt.js_lite_detect(bytes, filename, contentType);
    return id.length > 0 ? id : null;
  },
});

export const litePluginAnalytics: LitePluginModule = /*@__PURE__*/ Object.freeze({
  kind: "plugin",
  id: "dan_any.plugin.analytics",
  invoke: (method, config, input) => {
    if (
      method !== "heatmap" &&
      method !== "find_peak" &&
      method !== "content_stats" &&
      method !== "field_stats" &&
      method !== "daily_heatmap"
    ) {
      throw new Error(`dan-any lite: unknown analytics method '${method}'`);
    }
    const json = liteMbt.js_lite_analytics_records(
      toRecs(input as readonly LiteRecord[] | LiteColumns),
      method,
      encodeLiteAnalyticsOptions(config as LiteAnalyticsOptions | undefined),
    );
    return { report: parseLiteAnalyticsReport(method as LiteAnalyticsMethod, json) };
  },
});

export const litePluginCuration: LitePluginModule = /*@__PURE__*/ Object.freeze({
  kind: "plugin",
  id: "dan_any.plugin.curation",
  invoke: (method, config, input) => {
    const batches = toBatches(input as readonly (readonly LiteRecord[] | LiteColumns)[]);
    if (method === "align" || method === "estimate_offset") {
      const [aligned, json] = liteMbt.js_lite_align_batches_records(
        batches,
        (config as LiteAlignOptions | undefined) ?? null,
      ) as [LiteRecord[][], string];
      return { batches: aligned, report: json.length > 0 ? parseLiteAlignEstimates(json) : [] };
    }
    if (method === "align_and_merge") {
      return {
        records: liteMbt.js_lite_align_merge_records(
          batches,
          (config as LiteAlignOptions | undefined) ?? null,
        ) as LiteRecord[],
      };
    }
    if (method === "curate") {
      const opts = config as LiteCurateOptions | undefined;
      const tol = Math.max(0, Math.min(0xffffffff, Math.trunc(opts?.timeToleranceMs ?? 0))) >>> 0;
      const [resBatches, json] = liteMbt.js_lite_curate_batches_records(
        batches,
        opts ?? null,
        tol,
        opts?.applyAlignment === true,
      ) as [LiteRecord[][], string];
      return { batches: resBatches, report: parseLiteCurateReport(json) };
    }
    throw new Error(`dan-any lite: unknown curation method '${method}'`);
  },
});

export const litePluginDetaolu: LitePluginModule = /*@__PURE__*/ Object.freeze({
  kind: "plugin",
  id: "dan_any.plugin.detaolu",
  invoke: (method, config, input) => {
    if (method !== "apply") {
      throw new Error(`dan-any lite: unknown method '${method}' for dan_any.plugin.detaolu`);
    }
    const [records, reportJson] = liteMbt.js_lite_detaolu_records(
      toRecs(input as readonly LiteRecord[] | LiteColumns),
      (config as LiteProcessOptions | undefined) ?? null,
    ) as [LiteRecord[], string];
    return { records, report: parseLiteProcessReport(reportJson) };
  },
});

export const litePluginTimeline: LitePluginModule = /*@__PURE__*/ Object.freeze({
  kind: "plugin",
  id: "dan_any.plugin.timeline",
  invoke: (method, config, input) => {
    if (method !== "apply") {
      throw new Error(`dan-any lite: unknown method '${method}' for dan_any.plugin.timeline`);
    }
    const [records, reportJson] = liteMbt.js_lite_timeline_records(
      toRecs(input as readonly LiteRecord[] | LiteColumns),
      (config as LiteProcessOptions | undefined) ?? null,
    ) as [LiteRecord[], string];
    return { records, report: parseLiteProcessReport(reportJson) };
  },
});

export const litePluginTransform: LitePluginModule = /*@__PURE__*/ Object.freeze({
  kind: "plugin",
  id: "dan_any.plugin.transform",
  invoke: (method, config, input) => {
    if (method !== "apply") {
      throw new Error(`dan-any lite: unknown method '${method}' for dan_any.plugin.transform`);
    }
    const [records, reportJson] = liteMbt.js_lite_transform_records(
      toRecs(input as readonly LiteRecord[] | LiteColumns),
      (config as LiteProcessOptions | undefined) ?? null,
    ) as [LiteRecord[], string];
    return { records, report: parseLiteProcessReport(reportJson) };
  },
});

export const litePluginScriptConvert: LitePluginModule = /*@__PURE__*/ Object.freeze({
  kind: "plugin",
  id: "dan_any.plugin.script-convert",
  invoke: (method, config, input) => {
    const opts = (config ?? { direction: "simplified" }) as unknown as LiteScriptConvertOptions;
    if (method === "convert_text" || typeof input === "string") {
      return {
        text: liteMbt.js_lite_convert_script_text(
          String(input),
          opts.direction,
          encodeLiteScriptConvertCustom(opts.customEntries ?? []),
          opts.regional === true,
        ),
      };
    }
    if (method !== "apply") {
      throw new Error(`dan-any lite: unknown script-convert method '${method}'`);
    }
    const [records, reportJson] = liteMbt.js_lite_script_convert_stage_records(
      toRecs(input as readonly LiteRecord[] | LiteColumns),
      {
        scriptConvert: opts.direction,
        scriptConvertCustom: opts.customEntries,
        scriptConvertRegional: opts.regional,
      },
    ) as [LiteRecord[], string];
    return { records, report: parseLiteProcessReport(reportJson) };
  },
});

export const litePluginWatermark: LitePluginModule = /*@__PURE__*/ Object.freeze({
  kind: "plugin",
  id: "dan_any.plugin.watermark",
  invoke: (method, config, input) => {
    const recs = toRecs(input as readonly LiteRecord[] | LiteColumns);
    if (method === "inject" || method === "apply") {
      const [records, reportJson] = liteMbt.js_lite_inject_watermark_records(
        recs,
        normalizeWatermarkInjectConfig(config),
      ) as [LiteRecord[], string];
      return { records, report: parseLiteProcessReport(reportJson) };
    }
    if (method === "verify") {
      const vc = (config ?? {}) as unknown as LiteWatermarkVerifyOptions;
      return {
        report: parseLiteWatermarkReport(
          liteMbt.js_lite_verify_watermark_records(recs, vc.secret ?? "", vc.expectedResourceKey ?? ""),
        ),
      };
    }
    if (method === "strip") {
      return { records: liteMbt.js_lite_strip_watermark_records(recs) as LiteRecord[] };
    }
    throw new Error(`dan-any lite: unknown watermark method '${method}'`);
  },
});

/** Composed stage bundle (no monolithic kernel): timeline + script-convert + detaolu + transform + watermark. */
export const litePluginProcess: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([
  litePluginTimeline,
  litePluginScriptConvert,
  litePluginDetaolu,
  litePluginTransform,
  litePluginWatermark,
]);

export const liteAllAdapters: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([
  liteDetector,
  liteAdapterAiyifanJson,
  liteAdapterAnimekoJson,
  liteAdapterAnimekoSqlite,
  liteAdapterArtplayerJson,
  liteAdapterBahaJson,
  liteAdapterBiliJsonUp,
  liteAdapterBiliPbBstar,
  liteAdapterBiliPbCommand,
  liteAdapterBiliPb,
  liteAdapterBiliXml,
  liteAdapterDanuniV2Json,
  liteAdapterDanuniV2Pb,
  liteAdapterDanuniV3Bundle,
  liteAdapterDdplayJson,
  liteAdapterDplayerJson,
  liteAdapterHanjutvJson,
  liteAdapterHongguoJson,
  liteAdapterIqiyiPb,
  liteAdapterIqiyiXml,
  liteAdapterLeshiJson,
  liteAdapterMaiduiduiJson,
  liteAdapterMgtvJson,
  liteAdapterMiguJson,
  liteAdapterRenrenJson,
  liteAdapterSohuJson,
  liteAdapterTencentJson,
  liteAdapterTencentPb,
  liteAdapterTucaoXml,
  liteAdapterVodJson,
  liteAdapterXiguaJson,
  liteAdapterXiguaPb,
  liteAdapterYoukuJson,
  liteAdapterGenericAss,
  liteAdapterGenericDelimited,
  liteAdapterLanercJson,
  liteAdapter5dmJson,
  liteAdapterJiongciyuanJson,
  liteAdapterDongmanguoJson,
]);

export const liteAllExporters: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([
  liteExporterAiyifanJson,
  liteExporterAnimekoJson,
  liteExporterArtplayerJson,
  liteExporterBahaJson,
  liteExporterBiliPbBstar,
  liteExporterBiliPb,
  liteExporterBiliXml,
  liteExporterDanuniV2Json,
  liteExporterDanuniV2Pb,
  liteExporterDanuniV3Bundle,
  liteExporterDdplayJson,
  liteExporterDplayerJson,
  liteExporterHanjutvJson,
  liteExporterHongguoJson,
  liteExporterIqiyiPb,
  liteExporterIqiyiXml,
  liteExporterLeshiJson,
  liteExporterMaiduiduiJson,
  liteExporterMgtvJson,
  liteExporterMiguJson,
  liteExporterRenrenJson,
  liteExporterSohuJson,
  liteExporterTencentJson,
  liteExporterTencentPb,
  liteExporterTucaoXml,
  liteExporterVodJson,
  liteExporterXiguaJson,
  liteExporterXiguaPb,
  liteExporterYoukuJson,
  liteExporterGenericAss,
  liteExporterGenericDelimited,
  liteExporterLanercJson,
  liteExporter5dmJson,
  liteExporterJiongciyuanJson,
  liteExporterDongmanguoJson,
]);

export const liteAllPlugins: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([
  litePluginAnalytics,
  litePluginCuration,
  litePluginDetaolu,
  litePluginScriptConvert,
  litePluginTimeline,
  litePluginTransform,
  litePluginWatermark,
]);

export const liteAll: readonly LiteUseModule[] = /*@__PURE__*/ Object.freeze([
  liteAllAdapters,
  liteAllExporters,
  liteAllPlugins,
]);
