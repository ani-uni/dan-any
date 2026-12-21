// weight-formula 插件依赖注入双包回归测试：
// 1. JS 按需注入单个适配器（tree-shake）：仅注册的平台生效，未注入平台不命中
// 2. JS adapters/all 总打包表与 WASM full 14 平台集合一致
// 3. JS 多 DanAnyClient 实例隔离：互不污染各自注入的权重公式表，也不受函数式全局清空影响
// 4. JS 与 WASM 双后端 apply_default / extract_like_counts 逐字节一致
import { describe, test, expect } from "vite-plus/test";
import { fromBinary } from "@bufbuild/protobuf";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");

const jsBiliXml = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const jsIqiyiXml = await import("../bindings/js/dist/exports/adapters/iqiyi/xml/index.js");
const jsAllAdapters = await import("../bindings/js/dist/exports/adapters/all/index.js");
const jsWeightFormula = await import("../bindings/js/dist/exports/plugins/weight-formula/index.js");

const wasmAllAdapters = await import("../bindings/wasm/dist/exports/adapters/all/index.js");
const wasmWeightFormula = await import("../bindings/wasm/dist/exports/plugins/weight-formula/index.js");

const {
  WeightFormulaReportSchema,
  LikeCountReportSchema,
} = await import("../bindings/js/dist/gen/dan_any/v3/weight_formula_pb.js");

const BILI_XML =
  '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,8">hello</d></i>';
const IQIYI_XML =
  "<danmu><code>A00000</code><data><entry><int>0</int><list><bulletInfo><contentId>1</contentId><content>爱奇艺</content><showTime>5</showTime><color>ff0000</color><likeCount>15</likeCount><scoreLevel>3</scoreLevel></bulletInfo></list></entry></data></danmu>";

describe("weight-formula 插件依赖注入", () => {
  test("JS 按需注入单个适配器（tree-shake）：仅注入 bili 时不对 iqiyi 生效", async () => {
    jsWeightFormula.clearWeightFormulas();
    const client = jsPkg.createClient();
    client.use(jsBiliXml.component);
    client.use({ id: jsWeightFormula.PLUGIN_ID, component: jsWeightFormula.component });

    const biliBundle = await client.importBytes(BILI_XML, "dan_any.adapter.bili-xml");
    const resp = client.plugin(
      jsWeightFormula.PLUGIN_ID,
      "apply_default",
      new Uint8Array(0),
      biliBundle,
    );
    const out = fromBinary(jsPkg.v3.DanmakuBundleSchema, resp.outputBundle);
    expect(out.weightSignals.length).toBe(1);
    expect(out.weightSignals[0]!.value).toBeCloseTo(0.8, 5);

    // 函数式通道只注入 bili，不注入 iqiyi
    jsWeightFormula.clearWeightFormulas();
    jsWeightFormula.registerWeightFormulas(jsBiliXml.component);
    const iqiyiBundle = await jsIqiyiXml.importBytes(IQIYI_XML);
    const iqiyiResp = jsWeightFormula.pluginCall(
      jsWeightFormula.PLUGIN_ID,
      "extract_like_counts",
      new Uint8Array(0),
      iqiyiBundle,
    );
    expect(fromBinary(LikeCountReportSchema, iqiyiResp.report).matchedCount).toBe(0);

    // 注入 iqiyi 后立刻命中
    jsWeightFormula.registerWeightFormulas(jsIqiyiXml.component);
    const iqiyiResp2 = jsWeightFormula.pluginCall(
      jsWeightFormula.PLUGIN_ID,
      "extract_like_counts",
      new Uint8Array(0),
      iqiyiBundle,
    );
    const likeRep = fromBinary(LikeCountReportSchema, iqiyiResp2.report);
    expect(likeRep.matchedCount).toBe(1);
    expect(likeRep.entries[0]?.likeCount).toBe(15n);
    jsWeightFormula.clearWeightFormulas();
  });

  test("JS adapters/all 总打包权重表与 WASM full 平台集合一致且行为逐字节一致", async () => {
    await wasmPkg.ready;
    const jsPlatforms = [...jsAllAdapters.weightFormulaPlatforms()].sort();
    const wasmPlatforms = [...wasmAllAdapters.weightFormulaPlatforms()].sort();
    expect(jsPlatforms).toEqual(wasmPlatforms);
    expect(jsPlatforms).toEqual([
      "aiyifan",
      "bili",
      "danuni",
      "hanjutv",
      "hongguo",
      "iqiyi",
      "maiduidui",
      "mgtv",
      "migu",
      "renren",
      "sohu",
      "tencent",
      "xigua",
      "youku",
    ]);

    const jsClient = jsPkg.createClient();
    jsClient.use(jsAllAdapters.weightFormulaComponent());
    jsClient.use({ id: jsWeightFormula.PLUGIN_ID, component: jsWeightFormula.component });

    const wasmClient = await wasmPkg.createClient({ target: "wasm-gc" });
    const iqiyiBundle = await jsIqiyiXml.importBytes(IQIYI_XML);

    const jsDef = jsClient.plugin(
      jsWeightFormula.PLUGIN_ID,
      "apply_default",
      new Uint8Array(0),
      iqiyiBundle,
    );
    const wasmDef = wasmClient.plugin(
      wasmWeightFormula.PLUGIN_ID,
      "apply_default",
      new Uint8Array(0),
      iqiyiBundle,
    );
    expect(wasmDef.outputBundle).toEqual(jsDef.outputBundle);
    expect(wasmDef.report).toEqual(jsDef.report);
    expect(fromBinary(WeightFormulaReportSchema, jsDef.report).signalCount).toBe(1);

    const jsLikes = jsClient.plugin(
      jsWeightFormula.PLUGIN_ID,
      "extract_like_counts",
      new Uint8Array(0),
      iqiyiBundle,
    );
    const wasmLikes = wasmClient.plugin(
      wasmWeightFormula.PLUGIN_ID,
      "extract_like_counts",
      new Uint8Array(0),
      iqiyiBundle,
    );
    expect(wasmLikes.outputBundle).toEqual(jsLikes.outputBundle);
    expect(wasmLikes.report).toEqual(jsLikes.report);
    expect(fromBinary(LikeCountReportSchema, jsLikes.report).entries[0]?.likeCount).toBe(15n);

    // WASM 函数式通道也开箱可用
    const wasmFunc = wasmWeightFormula.pluginCall(
      wasmWeightFormula.PLUGIN_ID,
      "extract_like_counts",
      new Uint8Array(0),
      iqiyiBundle,
    );
    expect(wasmFunc.outputBundle).toEqual(jsLikes.outputBundle);
  });

  test("多 DanAnyClient 实例隔离：各自注入的权重公式表互不污染", async () => {
    const clientA = jsPkg.createClient();
    clientA.use(jsBiliXml.component);
    clientA.use({ id: jsWeightFormula.PLUGIN_ID, component: jsWeightFormula.component });

    const clientB = jsPkg.createClient();
    clientB.use(jsIqiyiXml.component);
    clientB.use({ id: jsWeightFormula.PLUGIN_ID, component: jsWeightFormula.component });

    // 即使函数式全局表被清空，两个 client 实例的 per-client 注入也不受影响
    jsWeightFormula.clearWeightFormulas();

    const biliBundle = await jsBiliXml.importBytes(BILI_XML);
    const iqiyiBundle = await jsIqiyiXml.importBytes(IQIYI_XML);

    // clientA 只注入了 bili
    expect(
      fromBinary(
        WeightFormulaReportSchema,
        clientA.plugin(jsWeightFormula.PLUGIN_ID, "apply_default", new Uint8Array(0), biliBundle).report,
      ).signalCount,
    ).toBe(1);
    expect(
      fromBinary(
        LikeCountReportSchema,
        clientA.plugin(jsWeightFormula.PLUGIN_ID, "extract_like_counts", new Uint8Array(0), iqiyiBundle).report,
      ).matchedCount,
    ).toBe(0);

    // clientB 只注入了 iqiyi
    expect(
      fromBinary(
        LikeCountReportSchema,
        clientB.plugin(jsWeightFormula.PLUGIN_ID, "extract_like_counts", new Uint8Array(0), iqiyiBundle).report,
      ).matchedCount,
    ).toBe(1);
    expect(
      fromBinary(
        WeightFormulaReportSchema,
        clientB.plugin(jsWeightFormula.PLUGIN_ID, "apply_default", new Uint8Array(0), biliBundle).report,
      ).signalCount,
    ).toBe(0);
  });
});
