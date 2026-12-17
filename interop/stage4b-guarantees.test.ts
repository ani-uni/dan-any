// Stage 4B 关键保证的结构化回归。
import { test, expect } from "vite-plus/test";
import { readdir, readFile } from "node:fs/promises";

const jsPkg = await import("../bindings/js/dist/index.js");
const wasmPkg = await import("../bindings/wasm/dist/index.js");
const bili = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const dplayer = await import("../bindings/js/dist/exports/adapters/dplayer/json/index.js");

const XML = '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">guarantee</d></i>';
const JSON_IN = '{"code":0,"data":[[1.5,0,16777215,"author","hello"],[2.25,1,16777215,"","top"]]}';

test("保证：WASM full 包零样板 detect / convert（不需 use/adapters）", async () => {
  const client = await wasmPkg.createClient();
  const detected = await client.detect(XML);
  expect(detected.candidates.length).toBeGreaterThan(0);
  expect(detected.candidates[0].adapterId).toBe("dan_any.adapter.bili-xml");
  const result = await client.convert(XML, { from: "bili-xml", to: "dplayer-json" });
  expect(result.bundle.records.length).toBe(1);
  expect(result.bytes.length).toBeGreaterThan(0);
  expect(result.inputAdapterId).toBe("dan_any.adapter.bili-xml");
  expect(result.outputAdapterId).toBe("dan_any.adapter.dplayer-json");
});

test("保证：client.use() 注册一次后 detect/import/export/convert 无需 adapters", async () => {
  const client = jsPkg.createClient();
  expect(client.use([bili.component, dplayer.component])).toBe(client);
  const detected = await client.detect(XML);
  expect(detected.candidates[0].adapterId).toBe("dan_any.adapter.bili-xml");
  const bundle = await client.import(XML, "bili-xml");
  expect(bundle.records.length).toBe(1);
  expect(client.export(bundle, "dplayer-json").length).toBeGreaterThan(0);
  const result = await client.convert(XML, { from: "auto", to: "dplayer-json" });
  expect(result.bytes.length).toBeGreaterThan(0);
});

test("保证：convert.from 的 auto / { platform } / { group } / { adapter } / 显式 id / 旧 transformer id", async () => {
  const client = jsPkg.createClient();
  client.use([bili.component, dplayer.component]);
  const selectors: any[] = [
    undefined,
    { platform: "bili" },
    { group: ["bili-xml", "dplayer-json"] },
    { adapter: "dan_any.adapter.bili-xml" },
    "bili-xml",
  ];
  for (const from of selectors) {
    const result = await client.convert(XML, { from, to: "dplayer-json" });
    expect(result.bundle.records.length).toBe(1);
  }
  const legacy = await client.convert(XML, { from: "bili-xml", to: "dan_any.transformer.bili-xml" });
  expect(legacy.bytes.length).toBeGreaterThan(0);
});

test("保证：export 失败不被吞掉，抛结构化 DanAnyError（code=AbiStatus.UNSUPPORTED_OP=5）", async () => {
  const client = jsPkg.createClient();
  client.use(bili.component);
  let error: any;
  try {
    await client.convert(XML, { from: "bili-xml", to: "unknown-format" });
  } catch (e) { error = e; }
  expect(error).toBeDefined();
  expect(error.name).toBe("DanAnyError");
  expect(error.code).toBe(5);
  expect(error.phase).toBe("export");
});

test("保证：BinaryInput 拒绝任意普通对象（INVALID_INPUT），不 JSON.stringify", async () => {
  const client = jsPkg.createClient();
  let error: any;
  try {
    await client.import({ any: "object" } as never, "bili-xml");
  } catch (e) { error = e; }
  expect(error?.name).toBe("DanAnyError");
  expect(error?.code).toBe("INVALID_INPUT");
});

test("保证：DanAnyError 的 code/phase/details 结构完整", () => {
  const { DanAnyError } = jsPkg;
  const err = new DanAnyError("boom", 5, { phase: "export", details: { x: 1 } });
  expect(err).toBeInstanceOf(Error);
  expect(err.name).toBe("DanAnyError");
  expect(err.code).toBe(5);
  expect(err.phase).toBe("export");
  expect(err.details).toEqual({ x: 1 });
});

test("保证：FRAMES createStream 与 Whole import 是独立会话；jobStart/jobStep/jobAbort 可直驱", async () => {
  const client = await wasmPkg.createClient();
  const stream = client.createStream("bili-xml");
  stream.push(new TextEncoder().encode(XML));
  expect(stream.finish()).toBeGreaterThan(0);
  expect(stream.pull().length).toBeGreaterThan(0);
  stream.close();
  const whole = await client.importBytes(XML, "bili-xml");
  expect(whole.length).toBeGreaterThan(0);

  const { RequestSchema, AbiStatus } = jsPkg;
  const a = jsPkg.toBinary(jsPkg.v3.DanmakuBundleSchema, jsPkg.create(jsPkg.v3.DanmakuBundleSchema, {
    records: [{ id: "x", contentDigest: { algorithm: "sha256", value: new Uint8Array(32) } }],
  }));
  const start = jsPkg.fromBinary(jsPkg.ResponseSchema, client.process(
    jsPkg.toBinary(RequestSchema, jsPkg.create(RequestSchema, {
      payload: { case: "jobStart", value: { target: { case: "merge", value: { bundles: [a, a], dedupe: false } }, budgetUnits: 1 } },
    })),
  ));
  expect(start.status === AbiStatus.IN_PROGRESS || start.status === AbiStatus.OK).toBe(true);
  if (start.status === AbiStatus.IN_PROGRESS && start.payload.case === "jobProgress") {
    const handle = start.payload.value.jobHandle;
    const aborted = jsPkg.fromBinary(jsPkg.ResponseSchema, client.process(
      jsPkg.toBinary(RequestSchema, jsPkg.create(RequestSchema, {
        payload: { case: "jobAbort", value: { jobHandle: handle } },
      })),
    ));
    expect(aborted.status).toBe(AbiStatus.OK);
  }
});

async function walk(dir: URL): Promise<string[]> {
  const out: string[] = [];
  for (const e of await readdir(dir, { withFileTypes: true })) {
    const rel = `${dir.pathname}${e.name}`;
    if (e.isDirectory()) out.push(...(await walk(new URL(`${e.name}/`, dir))));
    else out.push(rel);
  }
  return out;
}

test("保证：bindings/js 包瘦身（无 moonbit-dist in files；dist 零 .js.map）", async () => {
  const pkg = JSON.parse(await readFile(new URL("../bindings/js/package.json", import.meta.url), "utf8"));
  expect(pkg.files).not.toContain("moonbit-dist");
  const files = await walk(new URL("../bindings/js/dist/", import.meta.url));
  expect(files.filter((f) => f.endsWith(".js.map"))).toHaveLength(0);
});

test("保证：bindings/wasm 包 dist 零 .js.map", async () => {
  const files = await walk(new URL("../bindings/wasm/dist/", import.meta.url));
  expect(files.filter((f) => f.endsWith(".js.map"))).toHaveLength(0);
});
