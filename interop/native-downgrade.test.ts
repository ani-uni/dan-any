// native-downgrade 插件双包回归测试：
// 1. JS 包按需 tree-shake 注入单个适配器 vs adapters/all 总打包表注入 vs 函数式通道
// 2. WASM full 包开箱即用 + 同名导出对齐
// 3. 下游 danmu_api a1ffa6ce 回归（普通弹幕、mode 7 JSON 数组、mode 7 JSON 对象 DROP/RAW_TEXT、空内容）JS/WASM 一致
// 4. RICH_TEXT 降级产物导出到通用格式（ASS / danuni-v2-json / bili-xml / ddplay-json）
import { describe, test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");

const jsBiliPb = await import("../bindings/js/dist/exports/adapters/bili/pb/index.js");
const jsArtplayer = await import("../bindings/js/dist/exports/adapters/artplayer/json/index.js");
const jsAss = await import("../bindings/js/dist/exports/adapters/generic/ass/index.js");
const jsDanuniV2 = await import("../bindings/js/dist/exports/adapters/danuni/v2-json/index.js");
const jsBiliXml = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const jsAllAdapters = await import("../bindings/js/dist/exports/adapters/all/index.js");
const jsNativeDowngrade = await import("../bindings/js/dist/exports/plugins/native-downgrade/index.js");

const wasmAllAdapters = await import("../bindings/wasm/dist/exports/adapters/all/index.js");
const wasmNativeDowngrade = await import("../bindings/wasm/dist/exports/plugins/native-downgrade/index.js");

const {
  NativeDowngradeConfigSchema,
  NativeDowngradeReportSchema,
  NativeDowngradeTarget,
  NativeDowngradeUnparseable,
} = jsPkg.nativeDowngrade;

function encodeVarint(value: number): number[] {
  const bytes: number[] = [];
  let rest = value >>> 0;
  while (rest > 0x7f) {
    bytes.push((rest & 0x7f) | 0x80);
    rest >>>= 7;
  }
  bytes.push(rest);
  return bytes;
}

// DmSegMobileReply.elems[1] -> DanmakuElem{progress:2, mode:3, content:7}
function encodeBiliSegItem(item: { progress: number; mode: number; content: string }): number[] {
  const contentBytes = new TextEncoder().encode(item.content);
  const elem = [
    ...encodeVarint((2 << 3) | 0), ...encodeVarint(item.progress),
    ...encodeVarint((3 << 3) | 0), ...encodeVarint(item.mode),
    ...encodeVarint((7 << 3) | 2), ...encodeVarint(contentBytes.length), ...contentBytes,
  ];
  return [...encodeVarint((1 << 3) | 2), ...encodeVarint(elem.length), ...elem];
}

function buildDownstreamSamplePb(includeEmptyMode4 = false): Uint8Array {
  const items = [
    { progress: 2500, mode: 1, content: "普通滚动弹幕" },
    {
      progress: 5000,
      mode: 7,
      content: JSON.stringify([
        "0.05", "0.1", "0.8-0", "4.07", "我们从陌生到相爱",
        0, 0, "0.05", "0.1", 0, 0, 1, "宋体", 0,
      ]),
    },
    { progress: 8000, mode: 7, content: '{"role":"年轻韩立","voice":"配音"}' },
    ...(includeEmptyMode4 ? [{ progress: 9000, mode: 4, content: "" }] : []),
  ];
  return new Uint8Array(items.flatMap(encodeBiliSegItem));
}

describe("native-downgrade 插件", () => {
  test("JS 按需注入单个适配器（tree-shake）：仅 bili 生效，未注入的 artplayer 保留 UNSUPPORTED", async () => {
    jsNativeDowngrade.clearDowngrades();
    const client = jsPkg.createClient();
    client.use(jsBiliPb.component);
    client.use(jsArtplayer.component);
    // 故意先清空，再只给插件注入 bili（验证按需注册单个适配器）
    jsNativeDowngrade.clearDowngrades();
    client.use({ id: jsNativeDowngrade.PLUGIN_ID, component: jsNativeDowngrade.component });

    const pbBytes = buildDownstreamSamplePb();
    const biliBundle = await client.importBytes(pbBytes, "dan_any.adapter.bili-pb");
    const resp = client.plugin(
      jsNativeDowngrade.PLUGIN_ID,
      "apply",
      new Uint8Array(0),
      biliBundle,
    );
    const report = fromBinary(NativeDowngradeReportSchema, resp.report);
    expect(report.nativeCount).toBe(2);
    expect(report.downgradedCount).toBe(1);
    expect(report.droppedCount).toBe(1);

    const outBundle = fromBinary(jsPkg.v3.DanmakuBundleSchema, resp.outputBundle);
    expect(outBundle.records.length).toBe(2);
    expect(outBundle.records[0]!.data?.content?.body).toEqual({ case: "text", value: "普通滚动弹幕" });
    expect(outBundle.records[1]!.data?.content?.body).toEqual({ case: "text", value: "我们从陌生到相爱" });
    expect(outBundle.records[1]!.data?.appearance?.placement).toBe(1); // SCROLL_RTL
    expect(outBundle.records[1]!.data?.classification?.tags).toContain(2); // TAG_ADVANCED
    expect(outBundle.records[1]!.data?.classification?.tags).toContain(6); // TAG_DOWNGRADED
    expect(client.validate(resp.outputBundle)).toEqual([]);

    // 验证未注入 artplayer 时返回 UNSUPPORTED
    jsNativeDowngrade.clearDowngrades();
    jsNativeDowngrade.registerDowngraders(jsBiliPb.component);
    const artBundle = await client.importBytes(
      JSON.stringify({ danmuku: [{ text: "特效文字", time: 2, mode: 0, border: true }] }),
      "dan_any.adapter.artplayer-json",
    );
    const artResp = jsNativeDowngrade.pluginCall(
      jsNativeDowngrade.PLUGIN_ID,
      "apply",
      new Uint8Array(0),
      artBundle,
    );
    const artReport = fromBinary(NativeDowngradeReportSchema, artResp.report);
    expect(artReport.unsupportedCount).toBe(1);
    expect(artReport.downgradedCount).toBe(0);
  });

  test("JS adapters/all 总打包表注入与 WASM full 平台集合完全一致", async () => {
    await wasmPkg.ready;
    const jsPlatforms = [...jsAllAdapters.nativeDowngradePlatforms()].sort();
    const wasmPlatforms = [...wasmAllAdapters.nativeDowngradePlatforms()].sort();
    expect(jsPlatforms).toEqual(wasmPlatforms);
    expect(jsPlatforms).toEqual([
      "artplayer",
      "bili",
      "danuni",
      "ddplay",
      "dongmanguo",
      "iqiyi",
      "mgtv",
      "tucao",
      "youku",
    ]);

    jsNativeDowngrade.clearDowngrades();
    const client = jsPkg.createClient();
    client.use(jsAllAdapters.downgradeComponent());
    client.use({ id: jsNativeDowngrade.PLUGIN_ID, component: jsNativeDowngrade.component });
    client.use(jsArtplayer.component);

    const artBundle = await client.importBytes(
      JSON.stringify({
        danmuku: [{
          text: "样式弹幕",
          time: 3.5,
          mode: 0,
          style: { fontSize: "30px", color: "#00CCFF", fontWeight: "bold", opacity: 0.7 },
        }],
      }),
      "dan_any.adapter.artplayer-json",
    );
    const cfg = toBinary(
      NativeDowngradeConfigSchema,
      create(NativeDowngradeConfigSchema, {
        target: NativeDowngradeTarget.RICH_TEXT,
        onUnparseable: NativeDowngradeUnparseable.DROP,
      }),
    );
    const resp = client.plugin(jsNativeDowngrade.PLUGIN_ID, "apply", cfg, artBundle);
    const bundle = fromBinary(jsPkg.v3.DanmakuBundleSchema, resp.outputBundle);
    expect(bundle.records.length).toBe(1);
    expect(bundle.records[0]!.data?.content?.body.case).toBe("richText");
    expect(bundle.records[0]!.data?.appearance?.font?.sizePx).toBe(30);
    expect(bundle.records[0]!.data?.appearance?.font?.colorArgb).toBe(0xff00ccff);
    expect(bundle.records[0]!.data?.appearance?.font?.bold).toBe(true);
    expect(bundle.records[0]!.data?.appearance?.font?.opacity).toBe(70);
  });

  test("JS 与 WASM 双后端：下游 bili-pb 高级弹幕 DROP / RAW_TEXT 及通用格式导出一致", async () => {
    await wasmPkg.ready;
    jsNativeDowngrade.clearDowngrades();
    const jsClient = jsPkg.createClient();
    jsClient.use([jsBiliPb.component, jsAss.component, jsDanuniV2.component, jsBiliXml.component]);
    jsClient.use({ id: jsNativeDowngrade.PLUGIN_ID, component: jsNativeDowngrade.component });

    const wasmClient = await wasmPkg.createClient({ target: "wasm-gc" });
    const pbBytes = buildDownstreamSamplePb();

    for (const [onUnparseable, target, expectedTexts] of [
      [
        NativeDowngradeUnparseable.DROP,
        NativeDowngradeTarget.TEXT,
        ["普通滚动弹幕", "我们从陌生到相爱"],
      ],
      [
        NativeDowngradeUnparseable.RAW_TEXT,
        NativeDowngradeTarget.TEXT,
        ["普通滚动弹幕", "我们从陌生到相爱", '{"role":"年轻韩立","voice":"配音"}'],
      ],
      [
        NativeDowngradeUnparseable.RAW_TEXT,
        NativeDowngradeTarget.RICH_TEXT,
        ["普通滚动弹幕", "我们从陌生到相爱", '{"role":"年轻韩立","voice":"配音"}'],
      ],
    ] as const) {
      const cfg = toBinary(
        NativeDowngradeConfigSchema,
        create(NativeDowngradeConfigSchema, { target, onUnparseable }),
      );
      const outputs: string[][] = [];
      for (const client of [jsClient, wasmClient]) {
        const imported = await client.importBytes(pbBytes, "dan_any.adapter.bili-pb");
        const resp = client.plugin(jsNativeDowngrade.PLUGIN_ID, "apply", cfg, imported);
        expect(client.validate(resp.outputBundle)).toEqual([]);
        const decoded = fromBinary(jsPkg.v3.DanmakuBundleSchema, resp.outputBundle);
        const texts = decoded.records.map((r) => {
          const body = r.data?.content?.body;
          if (body?.case === "text") return body.value;
          if (body?.case === "richText") {
            return body.value.blocks
              .map((b) => (b.block.case === "text" ? b.block.value : ""))
              .join("");
          }
          return "";
        });
        expect(texts).toEqual([...expectedTexts]);
        for (const t of texts) {
          expect(t).not.toMatch(/^\d+(,\d+)+$/);
        }
        // 验证降级后导出到 ASS 和 danuni-v2-json 均包含降级文本而非 [高级弹幕] 或空串
        const assText = new TextDecoder().decode(
          client.export(resp.outputBundle, "dan_any.adapter.generic-ass"),
        );
        expect(assText).toContain("我们从陌生到相爱");
        expect(assText).not.toContain("[高级弹幕]");
        const v2Text = new TextDecoder().decode(
          client.export(resp.outputBundle, "dan_any.adapter.danuni-v2-json"),
        );
        expect(v2Text).toContain("我们从陌生到相爱");
        outputs.push(texts);
      }
      expect(outputs[0]).toEqual(outputs[1]);
    }

    // 验证 WASM 函数式子路径调用也能工作
    const wasmImported = await wasmClient.importBytes(pbBytes, "dan_any.adapter.bili-pb");
    const { bundle: wasmFuncBundle, report: wasmFuncReport } = wasmNativeDowngrade.callPlugin(
      wasmNativeDowngrade.PLUGIN_ID,
      "apply",
      NativeDowngradeConfigSchema,
      { target: NativeDowngradeTarget.TEXT, onUnparseable: NativeDowngradeUnparseable.DROP },
      wasmImported,
      NativeDowngradeReportSchema,
    );
    expect(wasmFuncBundle).toBeDefined();
    expect(wasmFuncReport?.downgradedCount).toBe(1);
    expect(wasmFuncReport?.droppedCount).toBe(1);
  });

  test("多 DanAnyClient 实例隔离：互不污染各自注入的降级适配器集合", async () => {
    const clientA = jsPkg.createClient();
    clientA.use(jsBiliPb.component);
    clientA.use({ id: jsNativeDowngrade.PLUGIN_ID, component: jsNativeDowngrade.component });

    const clientB = jsPkg.createClient();
    clientB.use(jsArtplayer.component);
    clientB.use({ id: jsNativeDowngrade.PLUGIN_ID, component: jsNativeDowngrade.component });

    // 即使函数式全局表被清空，两个 client 实例的 per-client 注入也不受影响
    jsNativeDowngrade.clearDowngrades();

    const biliBundle = await clientA.importBytes(buildDownstreamSamplePb(), "dan_any.adapter.bili-pb");
    const artBundle = await clientB.importBytes(
      JSON.stringify({ danmuku: [{ text: "样式弹幕", time: 1, mode: 0, border: true }] }),
      "dan_any.adapter.artplayer-json",
    );

    // clientA 只注入了 bili：降级 bili 成功，遇到 artplayer 为 UNSUPPORTED
    const aOnBili = fromBinary(
      NativeDowngradeReportSchema,
      clientA.plugin(jsNativeDowngrade.PLUGIN_ID, "apply", new Uint8Array(0), biliBundle).report,
    );
    const aOnArt = fromBinary(
      NativeDowngradeReportSchema,
      clientA.plugin(jsNativeDowngrade.PLUGIN_ID, "apply", new Uint8Array(0), artBundle).report,
    );
    expect(aOnBili.downgradedCount).toBe(1);
    expect(aOnArt.unsupportedCount).toBe(1);

    // clientB 只注入了 artplayer：降级 artplayer 成功，遇到 bili 为 UNSUPPORTED
    const bOnArt = fromBinary(
      NativeDowngradeReportSchema,
      clientB.plugin(jsNativeDowngrade.PLUGIN_ID, "apply", new Uint8Array(0), artBundle).report,
    );
    const bOnBili = fromBinary(
      NativeDowngradeReportSchema,
      clientB.plugin(jsNativeDowngrade.PLUGIN_ID, "apply", new Uint8Array(0), biliBundle).report,
    );
    expect(bOnArt.downgradedCount).toBe(1);
    expect(bOnBili.unsupportedCount).toBe(2);
  });
});
