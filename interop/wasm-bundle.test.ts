// WASM full 组合包：
//   1. 两个目标的产物都能用纯标量 ABI 驱动，内置组件的结果与逐包 MoonBit JS 逐字节一致；
//   2. WASM 包每个子路径的导出与 JS 包同名导出在同样输入下一致；
//   3. JS 包常规流程、wasm-gc、线性内存三方对同样输入逐字节一致。
import { test, expect } from "vite-plus/test";
import { readFile } from "node:fs/promises";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { Op, RequestSchema, ResponseSchema, ImportConfigSchema, ImportOutput } from "./gen/dan_any/abi/v1/abi_pb.js";
import { PluginRequestSchema, PluginResponseSchema, PluginStatus } from "./gen/dan_any/v3/plugin_pb.js";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const { HeatmapConfigSchema, HeatmapReportSchema } = await import(
  "../bindings/js/dist/gen/dan_any/v3/analytics_pb.js"
);
const { DetaoluConfigSchema } = await import("../bindings/js/dist/gen/dan_any/v3/detaolu_pb.js");
const { DedupeKeysSchema, FilterByKeysResultSchema } = await import(
  "../bindings/js/dist/gen/dan_any/v3/bundle_pb.js"
);
const { DmSegMobileReplySchema } = await import(
  "../bindings/js/dist/gen/compat/bilibili/dm/v1/dm_pb.js"
);

const A_XML = "dan_any.adapter.bili-xml";
const T_XML = "dan_any.transformer.bili-xml";
const A_JSON = "dan_any.adapter.dplayer-json";
const A_PB = "dan_any.adapter.bili-pb";
const T_PB = "dan_any.transformer.bili-pb";
const XML = new TextEncoder().encode(
  '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">bundle test</d></i>',
);
const DPLAYER_JSON = new TextEncoder().encode(
  '{"code":0,"data":[[1.5,0,16777215,"author","hello dplayer"],[2.25,1,16777215,"","top"]]}',
);
const BILI_PB = toBinary(
  DmSegMobileReplySchema,
  create(DmSegMobileReplySchema, {
    elems: [
      {
        id: 1n,
        progress: 1000,
        mode: 1,
        fontsize: 25,
        color: 16777215,
        midHash: "abc",
        content: "hello pb",
        ctime: 1700000000n,
        weight: 10,
      },
      {
        id: 2n,
        progress: 2500,
        mode: 4,
        fontsize: 25,
        color: 16777215,
        midHash: "def",
        content: "bottom pb",
        ctime: 1700000001n,
        weight: 6,
      },
    ],
  }),
);
const REGS_XML = [
  {
    id: A_XML,
    platform: "bili",
    carrier: "xml",
    canDetect: true,
    canImport: true,
    canExport: true,
    detectComponentId: A_XML,
    exportComponentId: T_XML,
  },
];
const FULL_FILES = ["dan-any-full.gc.wasm", "dan-any-full.wasm"] as const;
const SCALAR_EXPORTS = [
  "dan_any_abi_version",
  "dan_any_alloc",
  "dan_any_input_write_byte",
  "dan_any_process",
  "dan_any_result_len",
  "dan_any_result_read_byte",
  "dan_any_release",
];

const same = (actual: Uint8Array, expected: Uint8Array, what = "") =>
  expect(Buffer.from(actual).equals(Buffer.from(expected)), what).toBe(true);

// ---------- 公共辅助 ----------

function fullUrl(file: string) {
  return new URL(`../bindings/wasm/moonbit-dist/full/${file}`, import.meta.url);
}

async function instantiateFull(file: string) {
  const { instance } = await WebAssembly.instantiate(await readFile(fullUrl(file)), {});
  return instance.exports;
}

/** 用标量 ABI 驱动一个实例：Request 二进制 → Response 二进制。 */
function pumpOf(exports: WebAssembly.Exports): (request: Uint8Array) => Uint8Array {
  const e = exports as Record<string, (...args: number[]) => number | void>;
  return (request) => {
    e.dan_any_release!();
    const cap = e.dan_any_alloc!(request.length) as number;
    if (cap !== request.length) throw new Error(`alloc 失败：期望 ${request.length}，得到 ${cap}`);
    for (let i = 0; i < request.length; i++) e.dan_any_input_write_byte!(i, request[i]);
    const status = e.dan_any_process!(request.length) as number;
    if (status !== 0) throw new Error(`transport 失败：${status}`);
    const len = e.dan_any_result_len!() as number;
    const out = new Uint8Array(len);
    for (let i = 0; i < len; i++) out[i] = e.dan_any_result_read_byte!(i) as number;
    return out;
  };
}

/** ABI 组件帧：u32_be(id_len) + id + u64_be(seed) + payload。 */
function frame(id: string, payload: Uint8Array, seed: bigint = 0n): Uint8Array {
  const idBytes = new TextEncoder().encode(id);
  const out = new Uint8Array(4 + idBytes.length + 8 + payload.length);
  const view = new DataView(out.buffer);
  view.setUint32(0, idBytes.length, false);
  out.set(idBytes, 4);
  view.setBigUint64(4 + idBytes.length, seed, false);
  out.set(payload, 4 + idBytes.length + 8);
  return out;
}

function componentCall(
  pump: (r: Uint8Array) => Uint8Array,
  componentId: string,
  payload: Uint8Array,
): Uint8Array {
  const resp = fromBinary(
    ResponseSchema,
    pump(
      toBinary(
        RequestSchema,
        create(RequestSchema, { op: Op.COMPONENT_CALL, componentId, componentPayload: payload }),
      ),
    ),
  );
  expect(resp.status).toBe(0);
  expect(resp.componentResult).toBeDefined();
  return resp.componentResult!;
}

/** JS 核心：按宿主的方式注册 bili-xml 的三个 key，作为自动注册表的基准。 */
async function jsCorePump() {
  const bili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");
  const client = jsPkg.createClient();
  const parse = (p: Uint8Array) => {
    const v = new DataView(p.buffer, p.byteOffset, p.byteLength);
    const idLen = v.getUint32(0, false);
    return { seed: v.getBigUint64(4 + idLen, false), body: p.subarray(4 + idLen + 8) };
  };
  client.registerAdapterComponent(A_XML, (p: Uint8Array) => {
    const f = parse(p);
    return bili.component_import(f.body, f.seed as never);
  });
  client.registerAdapterComponent(`${A_XML}:detect`, (p: Uint8Array) =>
    Uint8Array.from([bili.component_detect(parse(p).body)]),
  );
  client.registerAdapterComponent(T_XML, (p: Uint8Array) => bili.component_export(parse(p).body));
  const { process } = client;
  return (request: Uint8Array) => process(request);
}

// 子路径入口按静态字符串导入：vite-node 不支持带多段变量的动态导入。
// [JS 包入口, WASM 包入口]
const SUBPATH_ENTRIES: Record<string, [() => Promise<any>, () => Promise<any>]> = {
  "adapters/bili/xml": [
    () => import("../bindings/js/dist/exports/adapters/bili/xml/index.js"),
    () => import("../bindings/wasm/dist/exports/adapters/bili/xml/index.js"),
  ],
  "adapters/bili/pb": [
    () => import("../bindings/js/dist/exports/adapters/bili/pb/index.js"),
    () => import("../bindings/wasm/dist/exports/adapters/bili/pb/index.js"),
  ],
  "adapters/dplayer/json": [
    () => import("../bindings/js/dist/exports/adapters/dplayer/json/index.js"),
    () => import("../bindings/wasm/dist/exports/adapters/dplayer/json/index.js"),
  ],
  "adapters/all": [
    () => import("../bindings/js/dist/exports/adapters/all/index.js"),
    () => import("../bindings/wasm/dist/exports/adapters/all/index.js"),
  ],
  "core/parser": [
    () => import("../bindings/js/dist/exports/core/parser/index.js"),
    () => import("../bindings/wasm/dist/exports/core/parser/index.js"),
  ],
  "core/processing": [
    () => import("../bindings/js/dist/exports/core/processing/index.js"),
    () => import("../bindings/wasm/dist/exports/core/processing/index.js"),
  ],
  "plugins/all": [
    () => import("../bindings/js/dist/exports/plugins/all/index.js"),
    () => import("../bindings/wasm/dist/exports/plugins/all/index.js"),
  ],
  "plugins/analytics": [
    () => import("../bindings/js/dist/exports/plugins/analytics/index.js"),
    () => import("../bindings/wasm/dist/exports/plugins/analytics/index.js"),
  ],
};

function sub(pkg: "js" | "wasm", npmPath: string) {
  return SUBPATH_ENTRIES[npmPath]![pkg === "js" ? 0 : 1]();
}

// ---------- 1. 产物与内置组件 ----------

for (const file of FULL_FILES) {
  test(`${file}：恰好 7 个标量导出，ECHO 与 JS 核心一致`, async () => {
    const bytes = await readFile(fullUrl(file));
    expect([...bytes.subarray(0, 4)]).toEqual([0, 0x61, 0x73, 0x6d]);
    const exports = await instantiateFull(file);
    expect(Object.keys(exports).sort()).toEqual([...SCALAR_EXPORTS].sort());
    expect((exports as Record<string, () => number>).dan_any_abi_version()).toBe(1);

    const jsCore = await import("../bindings/js/moonbit-dist/api.js");
    const echo = toBinary(
      RequestSchema,
      create(RequestSchema, {
        op: Op.ECHO,
        batch: toBinary(
          jsPkg.v3.ImportBatchSchema,
          create(jsPkg.v3.ImportBatchSchema, {}),
        ),
      }),
    );
    const echoed = pumpOf(exports)(echo);
    same(echoed, jsCore.dan_any_js_process(echo));
    expect(echoed).toEqual(Uint8Array.from([0x12, 0x00]));
  });

  test(`${file}：内置 bili-xml 的导入 / 检测 / 导出与逐包 MoonBit JS 逐字节一致`, async () => {
    const pump = pumpOf(await instantiateFull(file));
    const jsBili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");
    const batch = componentCall(pump, A_XML, frame(A_XML, XML));
    same(batch, jsBili.component_import(XML, 0n));
    same(componentCall(pump, T_XML, frame(T_XML, batch)), jsBili.component_export(batch));
    expect(componentCall(pump, `${A_XML}:detect`, frame(A_XML, XML))).toEqual(
      Uint8Array.from([1]),
    );
    expect(
      componentCall(pump, `${A_XML}:detect`, frame(A_XML, new Uint8Array([1, 2, 3]))),
    ).toEqual(Uint8Array.from([0]));
  });

  test(`${file}：辅助表（npm 路径 key、info、processing）与插件都可调用`, async () => {
    const pump = pumpOf(await instantiateFull(file));
    const info = new TextDecoder().decode(
      componentCall(pump, "npm:adapters/bili/xml:info", new Uint8Array(0)),
    );
    expect(info).toBe("dan_any.adapter.bili-xml|bili|xml");
    expect(
      new TextDecoder().decode(componentCall(pump, `${A_XML}:info`, new Uint8Array(0))),
    ).toBe(info);

    const key = "npm:adapters/bili/xml";
    const batch = componentCall(pump, key, frame(key, XML));
    const jsBili = await import("../bindings/js/moonbit-dist/exports/adapters/bili/xml/api.js");
    same(batch, jsBili.component_import(XML, 0n));
    same(componentCall(pump, `${key}:export`, frame(key, batch)), jsBili.component_export(batch));

    const jsProcessing = await import("../bindings/js/moonbit-dist/exports/core/processing/api.js");
    same(
      componentCall(pump, "dan_any.core.processing.extract_dedupe_keys", batch),
      jsProcessing.extract_dedupe_keys(batch),
    );

    const request = toBinary(
      PluginRequestSchema,
      create(PluginRequestSchema, {
        pluginId: "dan_any.plugin.analytics",
        method: "heatmap",
        config: toBinary(HeatmapConfigSchema, create(HeatmapConfigSchema, {})),
        batch,
      }),
    );
    const jsAnalytics = await import(
      "../bindings/js/moonbit-dist/exports/plugins/analytics/api.js"
    );
    const report = componentCall(pump, "dan_any.plugin.analytics", request);
    same(report, jsAnalytics.component_call(request));
    same(componentCall(pump, "npm:plugins/analytics", request), report);
    expect(fromBinary(PluginResponseSchema, report).status).toBe(PluginStatus.OK);
  });

  test(`${file}：不带注册信息的流式请求走自动注册表，与 JS 核心逐字节一致`, async () => {
    const importConfig = toBinary(
      ImportConfigSchema,
      create(ImportConfigSchema, {
        adapterId: A_XML,
        codec: 1,
        output: ImportOutput.FRAMES,
      }),
    );
    const run = (process: (r: Uint8Array) => Uint8Array) => {
      const open = fromBinary(
        ResponseSchema,
        process(
          toBinary(RequestSchema, create(RequestSchema, { op: Op.IMPORT_OPEN, importConfig })),
        ),
      );
      const rest = [
        { op: Op.IMPORT_PUSH, importChunk: XML },
        { op: Op.IMPORT_FINISH },
        { op: Op.IMPORT_PULL, importMaxBytes: 65536 },
      ].map((step) =>
        process(
          toBinary(
            RequestSchema,
            create(RequestSchema, { ...step, importHandle: open.importHandle }),
          ),
        ),
      );
      return { open, rest };
    };
    const expected = run(await jsCorePump());
    const actual = run(pumpOf(await instantiateFull(file)));
    // stream_handle 是实例内自增的序号，JS 核心在这个文件里被多个用例共用，两边不必相同。
    expect(actual.open.status).toBe(expected.open.status);
    expect(actual.open.error).toBe(expected.open.error);
    expect(expected.open.status).toBe(0);
    expect(actual.rest.length).toBe(expected.rest.length);
    for (let i = 0; i < actual.rest.length; i++) {
      same(actual.rest[i], expected.rest[i], `step ${i + 1}`);
    }
    // 辅助表里的 info key 若进了分发的组件表，会成为对任何输入都命中的假适配器，PUSH 就会在这里报错。
    expect(fromBinary(ResponseSchema, expected.rest[0]).status).toBe(0);
  });
}

// ---------- 2. 子路径一致：WASM 包子路径与 JS 包同名导出 ----------

for (const [path, bytes, extension] of [
  ["adapters/bili/xml", XML, "xml"],
  ["adapters/dplayer/json", DPLAYER_JSON, "json"],
] as const) {
  test(`子路径 ${path}：info / detect / import / export 与 JS 包一致`, async () => {
    const j = await sub("js", path);
    const w = await sub("wasm", path);
    await w.ready;
    expect(typeof w.ready.then).toBe("function");
    expect(w.info()).toBe(j.info());
    expect(await w.detect(bytes)).toBe(await j.detect(bytes));
    const jb = await j.importBytes(bytes);
    same(await w.importBytes(bytes), jb);
    same(w.exportBytes(jb), j.exportBytes(jb));
    const file = new File([bytes as BlobPart], `sample.${extension}`);
    same(await w.importBytes(file), await j.importBytes(file));
    same(w.component.component_import!(bytes), jb);
    expect(w.component.component_detect!(bytes)).toBe(1);
    expect(typeof w.setProgressCallback).toBe("function");
    w.setProgressCallback(() => {});
  });
}

test("子路径 plugins/analytics：runPlugin / pluginCall / callPlugin 与 JS 包一致（不依赖时区的方法）", async () => {
  const j = await sub("js", "plugins/analytics");
  const w = await sub("wasm", "plugins/analytics");
  await w.ready;
  expect(w.PLUGIN_ID).toBe(j.PLUGIN_ID);
  expect(w.PLUGIN_METHODS).toEqual(j.PLUGIN_METHODS);
  expect(w.available()).toBe(true);
  const batch = await (await sub("js", "adapters/bili/xml")).importBytes(XML);
  const config = toBinary(HeatmapConfigSchema, create(HeatmapConfigSchema, {}));
  const request = toBinary(
    PluginRequestSchema,
    create(PluginRequestSchema, {
      pluginId: j.PLUGIN_ID,
      method: "heatmap",
      config,
      batch,
    }),
  );
  same(w.runPlugin(request), j.runPlugin(request));
  const jr = j.callPlugin(j.PLUGIN_ID, "heatmap", HeatmapConfigSchema, {}, batch, HeatmapReportSchema);
  const wr = w.callPlugin(w.PLUGIN_ID, "heatmap", HeatmapConfigSchema, {}, batch, HeatmapReportSchema);
  same(toBinary(HeatmapReportSchema, wr), toBinary(HeatmapReportSchema, jr));
  same(
    w.pluginCall(w.PLUGIN_ID, "heatmap", config, batch).report,
    j.pluginCall(j.PLUGIN_ID, "heatmap", config, batch).report,
  );
});

test("子路径 core/processing：extractDedupeKeys / filterByKeys 与 JS 包一致", async () => {
  const j = await sub("js", "core/processing");
  const w = await sub("wasm", "core/processing");
  await w.ready;
  expect(w.available()).toBe(true);
  const batch = await (await sub("js", "adapters/bili/xml")).importBytes(XML);
  const jk = j.extractDedupeKeys(batch);
  const wk = w.extractDedupeKeys(batch);
  same(toBinary(DedupeKeysSchema, wk), toBinary(DedupeKeysSchema, jk));
  same(
    toBinary(FilterByKeysResultSchema, w.filterByKeys(batch, wk)),
    toBinary(FilterByKeysResultSchema, j.filterByKeys(batch, jk)),
  );
});

test("子路径 core/processing：filterByKeys(Uint8Array batch) 不丢记录", async () => {
  const j = await sub("js", "core/processing");
  const w = await sub("wasm", "core/processing");
  await w.ready;
  const batch = await (await sub("js", "adapters/bili/xml")).importBytes(XML);
  const empty = create(DedupeKeysSchema, { strict: [], content: [] });
  for (const pkg of [j, w]) {
    const result = pkg.filterByKeys(batch, empty);
    const decoded = fromBinary(jsPkg.v3.ImportBatchSchema, toBinary(jsPkg.v3.ImportBatchSchema, result.batch!));
    expect(decoded.records.length).toBeGreaterThan(0);
  }
});

test("子路径 plugins/all 与只有 available() 的子路径", async () => {
  const j = await sub("js", "plugins/all");
  const w = await sub("wasm", "plugins/all");
  await w.ready;
  expect(Object.keys(w.allPluginComponents)).toEqual(Object.keys(j.allPluginComponents));
  expect(Object.keys(w.allPluginComponents)).toHaveLength(6);
  for (const pkg of ["js", "wasm"] as const) {
    for (const path of ["core/parser", "adapters/all"]) {
      const mod = await sub(pkg, path);
      expect(mod.available(), `${pkg} ${path}`).toBe(true);
      await mod.ready;
    }
  }
});

// ---------- 3. 三方一致：JS 包常规流程 / wasm-gc / 线性内存 ----------

/** JS 包常规流程：显式注册三个适配器与全部插件。 */
async function jsClientWithAll() {
  const client = jsPkg.createClient();
  for (const [path, id] of [
    ["adapters/bili/xml", A_XML],
    ["adapters/dplayer/json", A_JSON],
    ["adapters/bili/pb", A_PB],
  ] as const) {
    client.registerComponentModule(id, (await sub("js", path)).component);
  }
  const { allPluginComponents } = await sub("js", "plugins/all");
  for (const [id, component] of Object.entries(allPluginComponents)) {
    client.registerPluginModule(id, component);
  }
  return client;
}

async function runFlow(client: any) {
  const heatmapConfig = toBinary(HeatmapConfigSchema, create(HeatmapConfigSchema, {}));
  const detaoluConfig = toBinary(
    DetaoluConfigSchema,
    create(DetaoluConfigSchema, { nonStrict: true }),
  );
  const out: Record<string, Uint8Array | number> = {};

  const xmlBatch = await client.import(XML, A_XML, { adapters: REGS_XML });
  const xmlBytes = toBinary(jsPkg.v3.ImportBatchSchema, xmlBatch);
  out.importXml = xmlBytes;
  out.exportXml = client.export(xmlBatch, T_XML);
  out.convertXml = (await client.convert(XML, { from: "auto", to: T_XML, adapters: REGS_XML }))
    .bytes;
  out.importJson = toBinary(
    jsPkg.v3.ImportBatchSchema,
    await client.import(DPLAYER_JSON, A_JSON, { codecHint: "none" }),
  );
  const pbBatch = await client.import(BILI_PB, A_PB, { codecHint: "none" });
  out.importPb = toBinary(jsPkg.v3.ImportBatchSchema, pbBatch);
  out.exportPb = client.export(pbBatch, T_PB);
  out.heatmap = client.plugin(
    "dan_any.plugin.analytics",
    "heatmap",
    heatmapConfig,
    xmlBytes,
  ).report;
  out.detaolu = client.plugin("dan_any.plugin.detaolu", "run", detaoluConfig, xmlBytes).report;

  // 流式导入 + 处理器插件：核心与插件必须在同一个 wasm 里协作。
  const stream = client.createStream(A_XML, {
    adapters: REGS_XML,
    codec: "none",
    processor: {
      pluginId: "dan_any.plugin.detaolu",
      method: "run",
      config: detaoluConfig,
    },
  });
  stream.push(new TextEncoder().encode("<i><chatid>42</chatid>"));
  stream.push(
    new TextEncoder().encode(
      '<d p="1.000,1,25,16777215,1516810212,0,abc,0,10">dup</d><d p="1.000,1,25,16777215,1516810212,0,abc,0,10">dup</d>',
    ),
  );
  stream.push(
    new TextEncoder().encode(
      '<d p="2.000,1,25,16777215,1516810213,0,def,0,10">other</d></i>',
    ),
  );
  out.streamCount = stream.finish();
  out.streamFrames = stream.pull();
  stream.close();

  const plain = client.createStream(A_XML, { adapters: REGS_XML, codec: "none" });
  plain.push(XML);
  out.plainCount = plain.finish();
  out.plainFrames = plain.pull();
  plain.close();
  return out;
}

test("三方一致：import / export / convert / plugin / 流式（含处理器插件）逐字节相同", async () => {
  const js = await runFlow(await jsClientWithAll());
  const gc = await runFlow(await wasmPkg.createClient({ target: "wasm-gc" }));
  const linear = await runFlow(await wasmPkg.createClient({ target: "wasm" }));
  expect(Object.keys(gc)).toEqual(Object.keys(js));
  expect(Object.keys(linear)).toEqual(Object.keys(js));
  for (const key of Object.keys(js)) {
    const expected = js[key];
    for (const [name, flow] of [
      ["wasm-gc", gc],
      ["wasm", linear],
    ] as const) {
      if (expected instanceof Uint8Array) {
        same(flow[key] as Uint8Array, expected, `${key} / ${name}`);
      } else {
        expect(flow[key], `${key} / ${name}`).toBe(expected);
      }
    }
  }
  // 结果非空，避免「两边都失败」造成的假一致。
  expect((js.streamFrames as Uint8Array).length).toBeGreaterThan(0);
  expect((js.plainFrames as Uint8Array).length).toBeGreaterThan(0);
  expect((js.exportPb as Uint8Array).length).toBeGreaterThan(0);
});
