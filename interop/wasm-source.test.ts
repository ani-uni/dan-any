// WASM 包 full 的加载：Node 默认加载、目标选择、自定义来源、路径守护、错误路径。
// ready 的惰性在 wasm-lazy.test.ts（需要包是第一次被加载）。
import { test, expect } from "vite-plus/test";
import { readFile, readdir } from "node:fs/promises";

const wasmPkg = await import("../bindings/wasm/dist/index.js");
const source = await import("../bindings/wasm/src/ts/wasm-source.ts");
const distDir = new URL("../bindings/wasm/dist/", import.meta.url);
const fullUrl = (file: string) => new URL(`../bindings/wasm/moonbit-dist/full/${file}`, import.meta.url);

const echo = () =>
  wasmPkg.toBinary(
    wasmPkg.RequestSchema,
    wasmPkg.create(wasmPkg.RequestSchema, {
      payload: {
        case: "echo",
        value: wasmPkg.create(wasmPkg.EchoRequestSchema, {
          bundle: wasmPkg.toBinary(wasmPkg.v3.DanmakuBundleSchema, wasmPkg.create(wasmPkg.v3.DanmakuBundleSchema, {})),
        }),
      },
    }),
  );

// 记录每次实例化所用的字节，用来判断加载的是哪个文件、加载了几次。
const instantiations: Uint8Array[] = [];
const realInstantiate = WebAssembly.instantiate;
(WebAssembly as any).instantiate = (src: BufferSource | WebAssembly.Module, imports?: WebAssembly.ImportObject) => {
  if (!(src instanceof WebAssembly.Module)) instantiations.push(new Uint8Array(src as ArrayBuffer));
  return (realInstantiate as any)(src, imports);
};

const same = (actual: Uint8Array, expected: Uint8Array) =>
  expect(Buffer.from(actual).equals(Buffer.from(expected))).toBe(true);

async function listJs(dir: URL, prefix = ""): Promise<string[]> {
  const out: string[] = [];
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const rel = prefix + entry.name;
    if (entry.isDirectory()) out.push(...(await listJs(new URL(`${entry.name}/`, dir), `${rel}/`)));
    else if (rel.endsWith(".js")) out.push(rel);
  }
  return out;
}

test("resolveTarget：auto 在支持 GC 的引擎上选 wasm-gc，显式指定原样返回", () => {
  expect(source.supportsWasmGc()).toBe(true);
  expect(source.resolveTarget("auto")).toBe("wasm-gc");
  expect(source.resolveTarget("wasm")).toBe("wasm");
  expect(source.resolveTarget("wasm-gc")).toBe("wasm-gc");
});

test("createClient({ target })：线性内存与 wasm-gc 各加载对应文件，之后复用实例", async () => {
  const linear = await readFile(fullUrl("dan-any-full.wasm"));
  const gc = await readFile(fullUrl("dan-any-full.gc.wasm"));
  const before = instantiations.length;
  const linearClient = await wasmPkg.createClient({ target: "wasm" });
  const gcClient = await wasmPkg.createClient({ target: "wasm-gc" });
  await wasmPkg.createClient({ target: "wasm" });
  await wasmPkg.createClient({ target: "wasm-gc" });
  expect(instantiations.length - before).toBe(2);
  same(instantiations[before]!, linear);
  same(instantiations[before + 1]!, gc);
  expect(linearClient.abiVersion()).toBe(1);
  expect(gcClient.abiVersion()).toBe(1);
});

test("createClient()：Node 下不传来源即可初始化，默认目标在当前引擎上是 wasm-gc", async () => {
  const client = await wasmPkg.createClient();
  const auto = await wasmPkg.createClient();
  expect(client.abiVersion()).toBe(1);
  same(client.process(echo()), Uint8Array.from([0x22, 0x00]));
  // 默认 client 与显式 client 共用同一个 wasm 实例；danAny 被多次等待返回同一个 client。
  expect(await wasmPkg.danAny).toBe(await wasmPkg.danAny);
  expect(auto).not.toBe(client);
});

test("createClient({ wasm })：使用传入的字节，不加载包内文件", async () => {
  const before = instantiations.length;
  const core = await readFile(new URL("../bindings/wasm/moonbit-dist/dan-any.wasm", import.meta.url));
  const client = await wasmPkg.createClient({ wasm: core });
  expect(instantiations.length - before).toBe(1);
  same(instantiations[instantiations.length - 1]!, core);
  expect(client.abiVersion()).toBe(1);
});

test("调用未内置的组件：报错指出宿主自定义组件需用 JS 包", async () => {
  const client = await wasmPkg.createClient();
  const batch = echo();
  expect(() => client.plugin("dan-any.not-builtin", "run", new Uint8Array(0), batch)).toThrow(
    /组件 dan-any\.not-builtin 不在 WASM 包的内置组件里[\s\S]*JS 包 @dan-uni\/dan-any/,
  );
});

test("路径守护：new URL 字面量只出现在 dist 根下的 full/lite 加载器里，四处字面量均指向真实 wasm", async () => {
  // 加载器模块可能被提进 dist 根下带 hash 的共享块，但字面量总是相对 dist/ 根，
  // 所以含字面量的文件必须直接位于 dist/ 下。
  const pattern = () =>
    /\bnew\s+URL\s*\(\s*('[^']+'|"[^"]+"|`[^`]+`)\s*,\s*import\.meta\.url\s*\)/dg;
  const expectedFull = ["../moonbit-dist/full/dan-any-full.gc.wasm", "../moonbit-dist/full/dan-any-full.wasm"];
  const expectedLite = ["../moonbit-dist/lite/dan-any-lite.gc.wasm", "../moonbit-dist/lite/dan-any-lite.wasm"];
  const carriers: { path: string; literals: string[] }[] = [];
  for (const path of await listJs(distDir)) {
    const literals = [...(await readFile(new URL(path, distDir), "utf8")).matchAll(pattern())].map(
      (m) => m[1]!.slice(1, -1),
    );
    if (literals.length === 0) continue;
    carriers.push({ path, literals });
    expect(path.includes("/"), path).toBe(false);
    for (const literal of literals) {
      const bytes = await readFile(new URL(literal, new URL(path, distDir)));
      expect(bytes.byteLength).toBeGreaterThan(100_000);
      expect([...bytes.subarray(0, 4)]).toEqual([0, 0x61, 0x73, 0x6d]);
    }
  }
  expect(carriers.length).toBe(2);
  const literalSets = carriers.map((c) => c.literals);
  expect(literalSets).toContainEqual(expectedFull);
  expect(literalSets).toContainEqual(expectedLite);
});

test("fetchWasm：返回 HTML 时提示 optimizeDeps.exclude", async () => {
  const fake = (async () =>
    new Response("<!doctype html><html></html>", { status: 200 })) as unknown as typeof fetch;
  await expect(source.fetchWasm(new URL("http://localhost/dan-any-full.gc.wasm"), fake)).rejects.toThrow(
    /不是 WebAssembly 字节（http:\/\/localhost\/dan-any-full\.gc\.wasm）[\s\S]*optimizeDeps\.exclude[\s\S]*"@ani-uni\/dan-any"/,
  );
});

test("fetchWasm：非 2xx 报状态码", async () => {
  const fake = (async () =>
    new Response("nope", { status: 404, statusText: "Not Found" })) as unknown as typeof fetch;
  await expect(source.fetchWasm(new URL("http://localhost/x.wasm"), fake)).rejects.toThrow(
    /加载失败：404 Not Found（http:\/\/localhost\/x\.wasm）/,
  );
});

test("fetchWasm：合法 wasm 原样返回字节", async () => {
  const bytes = await readFile(fullUrl("dan-any-full.gc.wasm"));
  const fake = (async () => new Response(bytes, { status: 200 })) as unknown as typeof fetch;
  same(await source.fetchWasm(new URL("http://localhost/x.wasm"), fake), bytes);
});

test("readWasmFile：Node 存在但缺少 getBuiltinModule 时提示显式传字节", async () => {
  const url = new URL("file:///tmp/dan-any-full.gc.wasm");
  await expect(
    source.readWasmFile(url, { versions: { node: "18.20.4" } }),
  ).rejects.toThrow(/Node 版本过低[\s\S]*file:\/\/\/tmp\/dan-any-full\.gc\.wasm[\s\S]*createClient\(\{ wasm: bytes \}\)/);
});

test("instantiateDanAny：导出缺失与 ABI 不符的报错", async () => {
  await expect(source.instantiateDanAny(source.GC_PROBE)).rejects.toThrow(
    /缺少导出函数 dan_any_abi_version/,
  );
});
