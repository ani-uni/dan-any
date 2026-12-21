// 动漫共和国 JSON 适配器：JS (@dan-uni/dan-any) 与 WASM (@ani-uni/dan-any) 逐字节一致。
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsDong = await import("../bindings/js/dist/exports/adapters/dongmanguo/json/index.js");
const wasmDong = await import("../bindings/wasm/dist/exports/adapters/dongmanguo/json/index.js");
const { DanmakuBundleSchema } = await import("../bindings/js/dist/gen/dan_any/v3/bundle_pb.js");

const SAMPLE = JSON.stringify({
  timestamp: 1797769932686,
  code: 200,
  success: true,
  msg: "操作成功",
  requestId: "req-1",
  data: {
    list: [
      {
        id: "326765836264103946",
        text: "滚动",
        time: 325,
        color: "#FFFFFF",
        author: "318258958771953664",
        likes: 1,
        fontSize: 25,
        skinId: "0",
        authorType: "user",
        reportableTarget: true,
      },
      {
        id: 2,
        text: "顶部",
        time: "1008",
        type: 1,
        color: "#80FF0000",
        author: 0,
        likes: 0,
        fontSize: 18,
        skinId: "0",
        authorType: "system",
        reportableTarget: false,
      },
      {
        id: 3,
        text: "特效",
        time: 1509,
        color: "#ABC",
        author: "42",
        likes: 0,
        fontSize: 36,
        skinId: "0",
        effect: "glow",
        authorType: "user",
        reportableTarget: true,
        unknownKey: "keep",
      },
    ],
    poolKey: "video:video-1",
    total: 3,
  },
});

const dec = new TextDecoder();

test("dongmanguo-json：detect / import / export (Embed & Pure) 在 JS 与 WASM 逐字节一致", async () => {
  await wasmDong.ready;
  const jsClient = jsPkg.createClient();
  jsClient.use(jsDong.component);
  const wasmClient = await wasmPkg.createClient();

  const detJs = await jsClient.detect(SAMPLE, { filename: "dongmanguo.json" });
  const detWasm = await wasmClient.detect(SAMPLE, { filename: "dongmanguo.json" });
  expect(detJs.candidates[0]?.adapterId).toBe("dan_any.adapter.dongmanguo-json");
  expect(detWasm.candidates[0]?.adapterId).toBe("dan_any.adapter.dongmanguo-json");

  const impCfg = jsDong.encodeImportOptions({ mediaId: "video-1" });
  const bJs = await jsClient.importBytes(SAMPLE, "dongmanguo-json", { config: impCfg });
  const bWasm = await wasmClient.importBytes(SAMPLE, "dongmanguo-json", { config: impCfg });
  expect(bWasm).toEqual(bJs);

  const bundle = fromBinary(DanmakuBundleSchema, bJs);
  expect(bundle.records.length).toBe(3);
  expect(bundle.records[0]!.id).toBe("326765836264103946");
  expect(bundle.records[1]!.id).toBe("2");
  expect(bundle.originMetas[bundle.origins[0]!.metaIndex]!.sourceMedia?.mediaId).toBe("video-1");
  expect(bundle.records[0]!.data?.time?.positionMs).toBe(325);
  expect(bundle.records[1]!.data?.appearance?.placement).toBe(3);
  expect(bundle.records[1]!.data?.appearance?.font?.colorArgb).toBe(0x80ff0000);
  expect(bundle.records[1]!.data?.appearance?.font?.opacity).toBe(50);
  expect(bundle.records[1]!.data?.appearance?.font?.sizePx).toBe(18);
  expect(bundle.records[2]!.data?.classification?.tags).toEqual([2]);
  expect(bundle.records[2]!.data?.content?.body.case).toBe("native");

  const expJs = jsClient.export(bJs, "dongmanguo-json");
  const expWasm = wasmClient.export(bWasm, "dongmanguo-json");
  expect(expWasm).toEqual(expJs);
  const parsed = JSON.parse(dec.decode(expJs));
  expect(parsed.code).toBe(200);
  expect(parsed.success).toBe(true);
  expect(parsed.msg).toBe("操作成功");
  expect(parsed.data.poolKey).toBe("video:video-1");
  expect(parsed.data.total).toBe(3);
  expect(parsed.data.list[0].id).toBe("326765836264103946");
  expect(parsed.data.list[0].time).toBe(325);
  expect(parsed.data.list[1].id).toBe(2);
  expect(parsed.data.list[1].author).toBe(0);
  expect(parsed.data.list[1].type).toBe(1);
  expect(parsed.data.list[2].effect).toBe("glow");
  expect(parsed.data.list[2].unknownKey).toBe("keep");
  expect(parsed.data.list[2].color).toBe("#ABC");

  const pureCfg = toBinary(
    jsPkg.adapterOptions.AdapterExportOptionsSchema,
    create(jsPkg.adapterOptions.AdapterExportOptionsSchema, {
      embedMode: jsPkg.adapterOptions.ExportEmbedMode.NONE,
    }),
  );
  const pureJs = jsClient.export(bJs, "dongmanguo-json", undefined, { config: pureCfg });
  const pureWasm = wasmClient.export(bWasm, "dongmanguo-json", undefined, { config: pureCfg });
  expect(pureWasm).toEqual(pureJs);
  const parsedPure = JSON.parse(dec.decode(pureJs));
  expect(parsedPure.dan_any).toBeUndefined();
  expect(parsedPure.data.list.length).toBe(3);
  expect(wasmDong.exportBytes(bWasm, { embedMode: wasmDong.ExportEmbedMode.NONE })).toEqual(pureJs);
});
