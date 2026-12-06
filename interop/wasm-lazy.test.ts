// ready 的惰性。单独一个文件：这里包是第一次被加载，能观察到「导入不加载、第一次等待才加载」。
import { test, expect } from "vite-plus/test";

// 记录每次实例化所用的 wasm 字节。
const instantiations: Uint8Array[] = [];
const realInstantiate = WebAssembly.instantiate;
(WebAssembly as any).instantiate = (
  src: BufferSource | WebAssembly.Module,
  imports?: WebAssembly.ImportObject,
) => {
  if (!(src instanceof WebAssembly.Module)) instantiations.push(new Uint8Array(src as ArrayBuffer));
  return (realInstantiate as any)(src, imports);
};

const wasmPkg = await import("../bindings/wasm/dist/index.js");

test("只导入、不等待：不发生任何 wasm 实例化", () => {
  expect(instantiations.length).toBe(0);
});

test("同步函数在 ready 之前调用会提示先 await ready", async () => {
  const loader = await import("../bindings/wasm/dist/full-loader.js");
  expect(() => loader.callComponentSync("npm:adapters/bili/xml:info", new Uint8Array(0))).toThrow(
    /请先 await ready/,
  );
  expect(instantiations.length).toBe(0);
});

test("ready 第一次被等待才加载，之后根入口与子路径复用同一个实例", async () => {
  await wasmPkg.ready;
  await wasmPkg.ready;
  expect(instantiations.length).toBe(1);
  const loader = await import("../bindings/wasm/dist/full-loader.js");
  await loader.ready;
  const sub = await import("../bindings/wasm/dist/exports/adapters/bili/xml/index.js");
  await sub.ready;
  await wasmPkg.createClient();
  expect(instantiations.length).toBe(1);
  expect(
    new TextDecoder().decode(loader.callComponentSync("npm:adapters/bili/xml:info", new Uint8Array(0))),
  ).toBe("dan_any.adapter.bili-xml|bili|xml");
});
