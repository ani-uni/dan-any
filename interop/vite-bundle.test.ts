// Vite 集成：把发布形态的 @ani-uni/dan-any（package.json 的 files 所列内容）放进 node_modules，
// 验证 dev（依赖预打包）与 build 都能把 full 的两个 .wasm 正确交给调用方，调用方零配置。
import { test, expect, beforeAll, afterAll } from "vite-plus/test";
import { createServer as createNetServer } from "node:net";
import { cp, mkdir, readFile, readdir, rm, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

// interop 不直接依赖 vite：从 vite-plus 的依赖里解析出它用的那一份，
// 不新增依赖，也不引入第二份 Vite。
const requireFromTest = createRequire(import.meta.url);
const viteUrl = pathToFileURL(
  createRequire(requireFromTest.resolve("vite-plus")).resolve("vite"),
).href;
const { build, createServer } = await import(/* @vite-ignore */ viteUrl);

const PKG = "@ani-uni/dan-any";
const WASM_MAGIC = [0, 0x61, 0x73, 0x6d];
// 夹具放在 interop/ 之下：@bufbuild/protobuf 向上找到 interop/node_modules。
const root = new URL("./.tmp/vite-bundle-app/", import.meta.url).pathname;
const pkgDir = join(root, "node_modules", PKG);

beforeAll(async () => {
  await rm(root, { recursive: true, force: true });
  // 必须是 node_modules 下的真实目录：指向仓库的软链接会被 Vite 当成 linked 依赖而跳过预打包。
  await mkdir(pkgDir, { recursive: true });
  const src = new URL("../bindings/wasm/", import.meta.url);
  // npm 总会带上 package.json（不在 files 里），这里显式复制。
  await cp(new URL("package.json", src), join(pkgDir, "package.json"));
  const files: string[] = JSON.parse(await readFile(new URL("package.json", src), "utf8")).files;
  for (const item of files) {
    await cp(new URL(item, src), join(pkgDir, item), { recursive: true });
  }
  await writeFile(join(root, "index.html"), '<!doctype html><html><body><script type="module" src="/src/main.js"></script></body></html>');
  await mkdir(join(root, "src"));
  await writeFile(
    join(root, "src/main.js"),
    `import { createClient } from "${PKG}";\nconst client = await createClient();\ndocument.body.textContent = String(client.abiVersion());\n`,
  );
});

afterAll(async () => {
  await rm(new URL("./.tmp/", import.meta.url), { recursive: true, force: true });
});

async function freePort(): Promise<number> {
  const server = createNetServer();
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const { port } = server.address() as { port: number };
  await new Promise<void>((resolve) => server.close(() => resolve()));
  return port;
}

const viteOptions = { root, configFile: false as const, logLevel: "error" as const, cacheDir: join(root, ".vite") };

test("Vite build：两个 full .wasm 作为资源输出，并被 JS 以 new URL 引用", async () => {
  await build(viteOptions);
  const dist = join(root, "dist");
  const assets = (await readdir(join(dist, "assets"))).filter((f) => f.endsWith(".wasm"));
  expect(assets).toHaveLength(2);
  const jsFiles = (await readdir(dist, { recursive: true }))
    .map(String)
    .filter((f) => f.endsWith(".js"));
  const code = (await Promise.all(jsFiles.map((f) => readFile(join(dist, f), "utf8")))).join("\n");
  expect(code).toMatch(/new URL\(/);
  for (const asset of assets) {
    expect(code, asset).toContain(asset);
    expect([...(await readFile(join(dist, "assets", asset))).subarray(0, 4)]).toEqual(WASM_MAGIC);
  }
}, 120_000);

test("Vite dev：依赖被预打包后，两个 full .wasm 仍可按模块 URL 取到", async () => {
  const port = await freePort();
  const server = await createServer({
    ...viteOptions,
    server: { port, strictPort: true, host: "127.0.0.1" },
  });
  await server.listen();
  try {
    const origin = `http://127.0.0.1:${port}`;
    const main = await server.transformRequest("/src/main.js");
    const spec = /from\s+["']([^"']*\.vite\/deps\/[^"']+\.js[^"']*)["']/.exec(main?.code ?? "")?.[1];
    expect(spec, "依赖应被预打包").toBeDefined();
    const depUrl = new URL(spec!, origin);
    let code = await (await fetch(depUrl)).text();
    // 预打包可能把加载器拆进同目录的共享 chunk：顺着相对导入找过去。
    for (const match of code.matchAll(/from\s+["'](\.\/chunk-[^"']+\.js[^"']*)["']/g)) {
      code += await (await fetch(new URL(match[1]!, depUrl))).text();
    }
    const wasmUrls = [...code.matchAll(/new URL\(\s*["'`]([^"'`]+\.wasm)["'`]/g)].map(
      (m) => new URL(m[1]!, depUrl),
    );
    expect(wasmUrls).toHaveLength(2);
    for (const url of wasmUrls) {
      const res = await fetch(url);
      expect(res.status, url.href).toBe(200);
      expect(res.headers.get("content-type")).toContain("application/wasm");
      expect([...new Uint8Array(await res.arrayBuffer()).subarray(0, 4)]).toEqual(WASM_MAGIC);
    }
  } finally {
    await server.close();
  }
}, 120_000);

test("Vite build（@ani-uni/dan-any/lite）：仅输出 2 个 lite .wasm，不拉入 full 或 protobuf", async () => {
  const liteRoot = new URL("./.tmp/vite-bundle-lite/", import.meta.url).pathname;
  const litePkgDir = join(liteRoot, "node_modules", PKG);
  await rm(liteRoot, { recursive: true, force: true });
  await mkdir(litePkgDir, { recursive: true });
  const src = new URL("../bindings/wasm/", import.meta.url);
  await cp(new URL("package.json", src), join(litePkgDir, "package.json"));
  const files: string[] = JSON.parse(await readFile(new URL("package.json", src), "utf8")).files;
  for (const item of files) {
    await cp(new URL(item, src), join(litePkgDir, item), { recursive: true });
  }
  await writeFile(
    join(liteRoot, "index.html"),
    '<!doctype html><html><body><script type="module" src="/src/main.js"></script></body></html>',
  );
  await mkdir(join(liteRoot, "src"));
  await writeFile(
    join(liteRoot, "src/main.js"),
    `import { importLite } from "${PKG}/lite";\nconst recs = await importLite('{"barrage_list":[{"id":"1","content":"hi","time_offset":"1000"}]}', "tencent-json");\ndocument.body.textContent = String(recs.length);\n`,
  );
  await build({ root: liteRoot, configFile: false as const, logLevel: "error" as const, cacheDir: join(liteRoot, ".vite") });
  const dist = join(liteRoot, "dist");
  const assets = (await readdir(join(dist, "assets"))).filter((f) => f.endsWith(".wasm"));
  expect(assets).toHaveLength(2);
  for (const asset of assets) {
    expect(asset).toContain("dan-any-lite");
    expect(asset).not.toContain("dan-any-full");
  }
  const jsFiles = (await readdir(dist, { recursive: true }))
    .map(String)
    .filter((f) => f.endsWith(".js"));
  const code = (await Promise.all(jsFiles.map((f) => readFile(join(dist, f), "utf8")))).join("\n");
  expect(code).not.toContain("dan-any-full");
  expect(code).not.toContain("DanmakuBundleSchema");
  await rm(liteRoot, { recursive: true, force: true });
}, 120_000);
