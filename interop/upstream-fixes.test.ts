// 上游 7 项修复与契约改进回归测试：
// 1. WASM 非分片组件传 onProgress 回退同步执行（danuni-v3-bundle / weight-formula）
// 2. weight-formula apply_default（含混合平台、manifest 与 PLUGIN_METHODS 同步）
// 3. client.import/importBytes 透传 options.filename + importFinish 分阶段 job 不读空输出
// 4. adapterCatalog danuni-v3-bundle 扩展名/MIME 与 client.detect extensions/mimes 排序
// 5. JS/WASM 根入口重导出 ProgressState 与进度枚举
// 6. client.detect 返回 Codec 枚举数值而非字符串
import { test, expect, vi } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { createDanAnyClient } from "../bindings/npm-shared/src/client.js";
import {
  RequestSchema,
  ResponseSchema,
  AbiStatus,
  BytesPayloadSchema,
  SessionOpenPayloadSchema,
  SessionPullPayloadSchema,
} from "../bindings/npm-shared/src/gen/dan_any/abi/v1/abi_pb.js";
import { WeightFormulaReportSchema } from "../bindings/js/dist/gen/dan_any/v3/weight_formula_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const jsCatalog = await import("../bindings/js/dist/exports/adapters/catalog/index.js");
const wasmCatalog = await import("../bindings/wasm/dist/exports/adapters/catalog/index.js");
const jsWeightFormula = await import("../bindings/js/dist/exports/plugins/weight-formula/index.js");
const wasmWeightFormula = await import("../bindings/wasm/dist/exports/plugins/weight-formula/index.js");
const jsLite = await import("../bindings/js/dist/exports/lite/all/index.js");
const wasmLite = await import("../bindings/wasm/dist/exports/lite/all/index.js");

const XML = new TextEncoder().encode(
  '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,8">hello</d></i>',
);

test("JS 与 WASM 根入口均导出 ProgressStateSchema 与进度枚举", () => {
  for (const pkg of [jsPkg, wasmPkg]) {
    expect(pkg.ProgressStateSchema).toBeDefined();
    expect(pkg.ProgressOperation.IMPORT).toBeGreaterThan(0);
    expect(pkg.ProgressPhase.DEDUPE).toBeGreaterThan(0);
    expect(pkg.ProgressPhase.DONE).toBeGreaterThan(0);
    expect(pkg.ProgressUnit.RECORDS).toBeGreaterThan(0);
    expect(pkg.progress.ProgressPhase).toBe(pkg.ProgressPhase);
  }
});

test("adapterCatalog 中 danuni-v3-bundle 具备 .binpb/.pb.bin 与 protobuf MIME", () => {
  for (const mod of [jsCatalog, wasmCatalog]) {
    const entry = mod.adapterCatalog.find(
      (e: any) => e.adapterId === "dan_any.adapter.danuni-v3-bundle",
    );
    expect(entry).toBeDefined();
    expect(entry.extensions).toEqual([".binpb", ".pb.bin"]);
    expect(entry.mimes).toEqual(["application/x-protobuf"]);
    expect(entry.canExport).toBe(true);
  }
});

test("weight-formula PLUGIN_METHODS 在 JS/WASM 中均声明 apply 与 apply_default", () => {
  for (const mod of [jsWeightFormula, wasmWeightFormula]) {
    expect(mod.PLUGIN_METHODS.apply).toBeDefined();
    expect(mod.PLUGIN_METHODS.apply_default).toMatchObject({
      input: "DanmakuBundle",
      config: "",
      report: "WeightFormulaReport",
      returnsBundle: true,
      resumable: false,
    });
  }
});

test("WASM 非分片组件传 onProgress：导出 danuni-v3-bundle 与调用 weight-formula.apply_default 成功", async () => {
  const client = await wasmPkg.createClient({ target: "wasm-gc" });
  const importPhases: number[] = [];
  const bundleBytes = await client.importBytes(XML, "dan_any.adapter.bili-xml", {
    filename: "sample.xml",
    codecHint: "none",
    onProgress: (p) => {
      if (p.state) importPhases.push(p.state.phase);
    },
  });
  expect(bundleBytes.length).toBeGreaterThan(0);
  const decoded = fromBinary(wasmPkg.v3.DanmakuBundleSchema, bundleBytes);
  expect(decoded.records.length).toBe(1);
  // importFinish job 按阶段让出，应观察到 DEDUPE 与 DONE。
  expect(importPhases).toContain(wasmPkg.ProgressPhase.DEDUPE);
  expect(importPhases).toContain(wasmPkg.ProgressPhase.DONE);

  // 非分片导出组件 danuni-v3-bundle 传 onProgress 不报错且产出有效字节。
  const exportEvents: number[] = [];
  const v3Out = client.export(bundleBytes, "dan_any.adapter.danuni-v3-bundle", undefined, {
    onProgress: (p) => {
      if (p.state) exportEvents.push(p.state.phase);
    },
  });
  expect(v3Out.length).toBeGreaterThan(0);
  expect(fromBinary(wasmPkg.v3.DanmakuBundleSchema, v3Out).records.length).toBe(1);
  expect(exportEvents).toContain(wasmPkg.ProgressPhase.DONE);

  // 非分片插件 weight-formula 传 onProgress 调用 apply_default 不报错且收到回调。
  const pluginEvents: number[] = [];
  const pluginResp = client.plugin(
    "dan_any.plugin.weight-formula",
    "apply_default",
    new Uint8Array(0),
    bundleBytes,
    {
      onProgress: (p) => {
        if (p.state) pluginEvents.push(p.state.phase);
      },
    },
  );
  expect(pluginEvents).toContain(wasmPkg.ProgressPhase.DONE);
  const weighted = fromBinary(wasmPkg.v3.DanmakuBundleSchema, pluginResp.outputBundle);
  expect(weighted.weightSignals.length).toBe(1);
  expect(weighted.weightSignals[0].value).toBeCloseTo(0.8, 5);
  const report = fromBinary(WeightFormulaReportSchema, pluginResp.report);
  expect(report.signalCount).toBe(1);
});

test("client.importBytes(Uint8Array, ..., { filename }) 正确透传 options.filename", async () => {
  const process = vi.fn((reqBytes: Uint8Array) => {
    const req = fromBinary(RequestSchema, reqBytes);
    if (req.payload.case === "importOpen") {
      return toBinary(
        ResponseSchema,
        create(ResponseSchema, {
          status: AbiStatus.OK,
          payload: { case: "sessionOpen", value: create(SessionOpenPayloadSchema, { handle: 1 }) },
        }),
      );
    }
    if (req.payload.case === "importPull") {
      return toBinary(
        ResponseSchema,
        create(ResponseSchema, {
          status: AbiStatus.OK,
          payload: { case: "sessionPull", value: create(SessionPullPayloadSchema, { output: new Uint8Array(0) }) },
        }),
      );
    }
    return toBinary(
      ResponseSchema,
      create(ResponseSchema, {
        status: AbiStatus.OK,
        payload: { case: "bytes", value: create(BytesPayloadSchema, { data: new Uint8Array(0) }) },
      }),
    );
  });
  const client = createDanAnyClient(
    { abiVersion: () => 1, process, registerComponent: () => {} },
    { autoEnv: false },
  );
  await client.importBytes(XML, "dan_any.adapter.bili-xml", { filename: "comment.xml.br" });
  const openReq = fromBinary(RequestSchema, process.mock.calls[0][0]);
  expect(openReq.payload.case).toBe("importOpen");
  if (openReq.payload.case === "importOpen") {
    expect(openReq.payload.value.config?.sourceFilename).toBe("comment.xml.br");
  }
});

test("client.detect 返回 Codec 枚举数值，并利用 extensions/mimes 优先排序", async () => {
  const client = await wasmPkg.createClient({ target: "wasm-gc" });

  // 1. 返回的 codec 应为 Codec 枚举数字，而非字符串 "none"。
  const detected = await client.detect(XML, { filename: "foo.xml" });
  expect(detected.candidates.length).toBe(1);
  expect(detected.codec).toBe(wasmPkg.parser.Codec.NONE);
  expect(detected.candidates[0].codec).toBe(wasmPkg.parser.Codec.NONE);
  expect(typeof detected.codec).toBe("number");

  // 2. 传入 .db 后缀时，animeko-sqlite 应排到最前尝试。
  const testedDb: string[] = [];
  await client.detect(new Uint8Array([1, 2, 3]), {
    filename: "local.db",
    onProgress: (p) => {
      if (p.state?.componentId && !testedDb.includes(p.state.componentId)) {
        testedDb.push(p.state.componentId);
      }
    },
  });
  expect(testedDb[0]).toBe("dan_any.adapter.animeko-sqlite");

  // 3. 传入 .binpb 后缀与 protobuf MIME 时，优先尝试 danuni-v2-pb / danuni-v3-bundle。
  const testedBinpb: string[] = [];
  await client.detect(new Uint8Array([1, 2, 3]), {
    filename: "archive.binpb",
    contentType: "application/x-protobuf",
    onProgress: (p) => {
      if (p.state?.componentId && !testedBinpb.includes(p.state.componentId)) {
        testedBinpb.push(p.state.componentId);
      }
    },
  });
  expect(["dan_any.adapter.danuni-v2-pb", "dan_any.adapter.danuni-v3-bundle"]).toContain(
    testedBinpb[0],
  );
  expect(["dan_any.adapter.danuni-v2-pb", "dan_any.adapter.danuni-v3-bundle"]).toContain(
    testedBinpb[1],
  );
});

test("根入口与 ./core/digest 暴露语义 SHA-256 computeContentDigest / fillBundleDigests（JS/WASM 逐字节一致）", async () => {
  const jsDigest = await import("../bindings/js/dist/exports/core/digest/index.js");
  const wasmDigest = await import("../bindings/wasm/dist/exports/core/digest/index.js");
  await wasmPkg.ready;
  await wasmDigest.ready;

  const client = await wasmPkg.createClient({ target: "wasm-gc" });
  const imported = await client.import(XML, "dan_any.adapter.bili-xml", { codecHint: "none" });
  const rec = imported.records[0]!;
  const dm = rec.data!;
  const expected = rec.contentDigest!;
  expect(expected.algorithm).toBe("sha256");
  expect(expected.value.length).toBe(32);

  for (const mod of [jsPkg, wasmPkg, jsDigest, wasmDigest]) {
    const d = mod.computeContentDigest(dm);
    expect(d.algorithm).toBe("sha256");
    expect(d.value).toEqual(expected.value);
  }

  // 清除 contentDigest 后调用 fillBundleDigests 应精确恢复。
  const stripped = create(jsPkg.v3.DanmakuBundleSchema, {
    ...imported,
    records: imported.records.map((r) => ({ ...r, contentDigest: undefined })),
  });
  for (const mod of [jsPkg, wasmPkg, jsDigest, wasmDigest]) {
    const filled = mod.fillBundleDigests(stripped);
    expect(filled.records[0]!.contentDigest?.value).toEqual(expected.value);
  }
});

test("detectRuntimeProfile 保持 memoryLimitMB(OS/cgroup) 与 heapLimitMB(V8) 解耦，isMemoryUnderPressure 分别比对 rss 与 heapUsed", async () => {
  const jsRuntime = await import("../bindings/js/dist/runtime.js");
  const wasmRuntime = await import("../bindings/wasm/dist/runtime.js");
  for (const mod of [jsPkg, jsRuntime, wasmRuntime]) {
    const base = mod.detectRuntimeProfile();
    expect(base.runtime).toBe("node");
    expect(base.heapLimitMB).toBeDefined();
    expect(base.memoryLimitMB).toBeGreaterThan(0);

    // 传入较小的 heapLimitMB 仅收紧 heapLimitMB 与 tier，不污染 OS/cgroup memoryLimitMB
    const constrained = mod.detectRuntimeProfile({ heapLimitMB: 256 });
    expect(constrained.memoryLimitMB).toBe(base.memoryLimitMB);
    expect(constrained.heapLimitMB).toBeLessThanOrEqual(256);
    expect(constrained.tier).toBe("constrained");
    expect(
      mod.selectRecommendedBackend({
        engine: "full",
        heapLimitMB: 256,
      }),
    ).toBe("js");

    // 模拟 2 GB 容器（RSS 远未达 1.4 GB）且 V8 heapLimit 宽松时不应误报压力
    expect(
      mod.isMemoryUnderPressure(
        {
          tier: "balanced",
          memoryLimitMB: 8192,
          heapLimitMB: 4096,
          cpuCount: 4,
          runtime: "node",
          wasmCapability: "wasm-gc",
        },
        0.7,
      ),
    ).toBe(false);

    // 极小 heapLimitMB 触发 heapUsed 压力（即便 OS memoryLimitMB 很大）
    expect(
      mod.isMemoryUnderPressure(
        {
          tier: "high",
          memoryLimitMB: 65536,
          heapLimitMB: 1,
          cpuCount: 4,
          runtime: "node",
          wasmCapability: "wasm-gc",
        },
        0.7,
      ),
    ).toBe(true);
  }
});

test("createBundleFromRecords 与 client.importRecords：直接构造带 OriginMeta/渐变色标/SHA-256 contentDigest 的规范 DanmakuBundle（JS/WASM 一致）", async () => {
  await wasmPkg.ready;
  const jsClient = jsPkg.createClient();
  const wasmClient = await wasmPkg.createClient({ target: "wasm-gc" });
  const jsBiliXml = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
  const jsAss = await import("../bindings/js/dist/exports/adapters/generic/ass/index.js");
  jsClient.use([jsBiliXml.component, jsAss.component]);

  const inputRecords = [
    {
      id: "9001",
      positionMs: 10500,
      placement: 1,
      colorRgb: 0xff0000,
      gradEndRgb: 0x00ff00,
      fontSize: 25,
      author: "user1",
      text: "渐变弹幕",
      sourceTag: "bili",
      weight: 0.85,
    },
    {
      id: "9002",
      positionMs: 12000,
      placement: 3,
      colorRgb: 0xffffff,
      gradEndRgb: -1,
      fontSize: 28,
      sendTime: 1700000000,
      author: "user2",
      text: "顶部弹幕",
      sourceTag: "tencent",
    },
  ];

  const jsBundle = jsPkg.createBundleFromRecords(inputRecords, { mediaId: "ep42" });
  const wasmBundle = wasmPkg.createBundleFromRecords(inputRecords, { mediaId: "ep42" });
  const jsClientBundle = jsClient.importRecords(inputRecords, { mediaId: "ep42" });
  const wasmClientBundle = wasmClient.importRecords(inputRecords, { mediaId: "ep42" });

  expect(wasmBundle).toEqual(jsBundle);
  expect(jsClientBundle).toEqual(jsBundle);
  expect(wasmClientBundle).toEqual(jsBundle);

  expect(jsBundle.records.length).toBe(2);
  expect(jsBundle.originMetas.length).toBe(2);
  expect(jsBundle.origins.length).toBe(2);
  expect(jsBundle.originLinks.length).toBe(2);
  expect(jsBundle.weightSignals.length).toBe(1);
  expect(jsBundle.weightSignals[0]!.value).toBeCloseTo(0.85, 5);

  // 渐变色标 positionPermille 为 undefined（与 ddplay-json 适配器完全一致），且 contentDigest 与 computeContentDigest 逐字节一致
  const r0 = jsBundle.records[0]!;
  const stops = r0.data?.appearance?.font?.gradient?.stops ?? [];
  expect(stops.length).toBe(2);
  expect(stops[0]!.colorArgb).toBe(0xffff0000);
  expect(stops[0]!.positionPermille).toBeUndefined();
  expect(stops[1]!.colorArgb).toBe(0xff00ff00);
  expect(stops[1]!.positionPermille).toBeUndefined();
  expect(r0.data?.author?.id?.domain).toBe("bili");
  expect(r0.contentDigest?.value).toEqual(jsPkg.computeContentDigest(r0.data!).value);

  // 直接导出为 ASS / bili-xml，无需 ddplay-json JSON.stringify 往返
  const jsBytes = jsClient.importRecordsBytes(inputRecords, { mediaId: "ep42" });
  const xmlJs = new TextDecoder().decode(jsClient.export(jsBytes, "bili-xml"));
  const xmlWasm = new TextDecoder().decode(wasmClient.export(jsBytes, "bili-xml"));
  expect(xmlWasm).toBe(xmlJs);
  expect(xmlJs).toContain("渐变弹幕");
  expect(xmlJs).toContain("顶部弹幕");

  const assOut = new TextDecoder().decode(jsClient.export(jsBytes, "generic-ass"));
  expect(assOut).toContain("渐变弹幕");
});

test("含 U+0008 等 XML 1.0 非法字符的弹幕：Full/Lite 在 JS/WASM 下导出 XML 过滤非法字符，导出 JSON 保留转义", async () => {
  const sampleJson = new TextEncoder().encode(
    '{"count":1,"comments":[{"p":"1.00,1,16777215,[qq]","m":"甲\\b乙\\u0000\\t\\n\\r😀"}]}',
  );
  const decoder = new TextDecoder();

  await wasmPkg.ready;
  const [jsDdplay, jsBiliXml, jsIqiyiXml, jsTucaoXml] = await Promise.all([
    import("../bindings/js/dist/exports/adapters/ddplay/json/index.js"),
    import("../bindings/js/dist/exports/adapters/bili/xml/index.js"),
    import("../bindings/js/dist/exports/adapters/iqiyi/xml/index.js"),
    import("../bindings/js/dist/exports/adapters/tucao/xml/index.js"),
  ]);
  const jsClient = jsPkg.createClient();
  jsClient.use([
    jsDdplay.component,
    jsBiliXml.component,
    jsIqiyiXml.component,
    jsTucaoXml.component,
  ]);
  const wasmClient = await wasmPkg.createClient({ target: "wasm-gc" });

  const jsBundle = await jsClient.importBytes(sampleJson, "ddplay-json");
  const wasmBundle = await wasmClient.importBytes(sampleJson, "ddplay-json");

  for (const target of ["bili-xml", "iqiyi-xml", "tucao-xml"] as const) {
    const outJs = decoder.decode(jsClient.export(jsBundle, target));
    const outWasm = decoder.decode(wasmClient.export(wasmBundle, target));
    expect(outWasm).toBe(outJs);
    expect(outJs).not.toContain("\u0008");
    expect(outJs).not.toContain("\u0000");
    expect(outJs).toContain("甲乙\t\n");
    expect(outJs).toContain("😀");
  }
  const fullJsonOut = decoder.decode(jsClient.export(jsBundle, "ddplay-json"));
  expect(JSON.parse(fullJsonOut).comments[0].m).toBe("甲\b乙\u0000\t\n\r😀");

  const jsLiteClient = (await jsLite.createLiteClient()).use(jsLite.liteAll);
  const wasmLiteClient = (await wasmLite.createLiteClient()).use(wasmLite.liteAll);
  const jsLiteRecs = jsLiteClient.import(sampleJson, "ddplay-json");
  const wasmLiteRecs = wasmLiteClient.import(sampleJson, "ddplay-json");
  expect(jsLiteRecs[0]!.text).toBe("甲\b乙\u0000\t\n\r😀");
  expect(wasmLiteRecs[0]!.text).toBe("甲\b乙\u0000\t\n\r😀");

  for (const target of ["bili-xml", "iqiyi-xml", "tucao-xml"] as const) {
    const outJs = decoder.decode(jsLiteClient.export(jsLiteRecs, target, { lossyMarker: false }));
    const outWasm = decoder.decode(wasmLiteClient.export(wasmLiteRecs, target, { lossyMarker: false }));
    expect(outWasm).toBe(outJs);
    expect(outJs).not.toContain("\u0008");
    expect(outJs).not.toContain("\u0000");
    expect(outJs).toContain("甲乙\t\n\r😀");
  }
  const liteJsonJs = decoder.decode(
    jsLiteClient.export(jsLiteRecs, "ddplay-json", { lossyMarker: false }),
  );
  const liteJsonWasm = decoder.decode(
    wasmLiteClient.export(wasmLiteRecs, "ddplay-json", { lossyMarker: false }),
  );
  expect(JSON.parse(liteJsonJs).comments[0].m).toBe("甲\b乙\u0000\t\n\r😀");
  expect(JSON.parse(liteJsonWasm).comments[0].m).toBe("甲\b乙\u0000\t\n\r😀");
});

