// WASM 模块的读取与实例化：只接收 URL 或字节，不出现 import.meta.url（那只在 internal/full-loader.ts）。
// 不写 import "node:…"：静态可分析的导入会让 Vite 在浏览器构建里输出 externalized 警告，
// 而 process.getBuiltinModule 对打包器不可见。

/** 可作为 WASM 模块来源的形态。 */
export type WasmSource = BufferSource | Response | Promise<BufferSource | Response>;

export type WasmTarget = "wasm-gc" | "wasm";

/** 标量 ABI v1：与宿主之间只经由 Request / Response 二进制与逐字节的缓冲读写。 */
export interface ScalarAbi {
  abiVersion(): number;
  process(request: Uint8Array): Uint8Array;
  release(): void;
}

/** Node 宿主上用到的 process 成员（不从 node:types 取，保持这个文件对打包器中立）。 */
export interface NodeHost {
  versions?: { node?: string };
  getBuiltinModule?: (id: string) => unknown;
}

const ABI_VERSION = 1;
const REQUIRED_EXPORTS = [
  "dan_any_abi_version",
  "dan_any_alloc",
  "dan_any_input_write_byte",
  "dan_any_process",
  "dan_any_result_len",
  "dan_any_result_read_byte",
  "dan_any_release",
];
const WASM_MAGIC = [0x00, 0x61, 0x73, 0x6d];

function nodeHost(): NodeHost | undefined {
  return (globalThis as { process?: NodeHost }).process;
}

function isNodeHost(): boolean {
  return typeof nodeHost()?.versions?.node === "string";
}

/** Node：读盘（fetch 不支持 file://）。host 仅供测试注入。 */
export async function readWasmFile(
  url: URL,
  host: NodeHost | undefined = nodeHost(),
): Promise<BufferSource> {
  if (typeof host?.getBuiltinModule !== "function") {
    throw new Error(
      `dan-any 当前 Node 版本过低（需要 ≥ 20.16 / 22.3），无法读取 ${url}；请用 createClient({ wasm: bytes }) 显式传入模块字节`,
    );
  }
  const fs = host.getBuiltinModule("node:fs/promises") as {
    readFile(path: URL): Promise<BufferSource>;
  };
  return fs.readFile(url);
}

/** 浏览器 / Worker：fetch 后校验魔数。fetchImpl 仅供测试注入。 */
export async function fetchWasm(url: URL, fetchImpl: typeof fetch = fetch): Promise<ArrayBuffer> {
  const response = await fetchImpl(url);
  if (!response.ok) {
    throw new Error(
      `dan-any WASM 模块加载失败：${response.status} ${response.statusText}（${url}）`,
    );
  }
  const bytes = await response.arrayBuffer();
  const head = new Uint8Array(bytes, 0, Math.min(4, bytes.byteLength));
  if (head.length !== 4 || head.some((byte, i) => byte !== WASM_MAGIC[i])) {
    throw new Error(
      `dan-any WASM 模块来源不是 WebAssembly 字节（${url}）。Vite 6/7 开发模式下依赖预打包会改写模块 URL，请在 vite.config 的 optimizeDeps.exclude 加入 "@ani-uni/dan-any"`,
    );
  }
  return bytes;
}

/** 按宿主选择读取方式：Node 读盘，其余 fetch。 */
export async function loadWasmFrom(url: URL): Promise<BufferSource> {
  return isNodeHost() ? readWasmFile(url) : fetchWasm(url);
}

/** 仅含 struct { i32 } 类型的最小模块：不支持 GC 的引擎会拒绝它。 */
export const GC_PROBE = Uint8Array.from([
  0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, 0x01, 0x05, 0x01, 0x5f, 0x01, 0x7f, 0x00,
]);

/** 宿主是否支持 wasm-gc。 */
export function supportsWasmGc(): boolean {
  try {
    return WebAssembly.validate(GC_PROBE);
  } catch {
    return false;
  }
}

/** "auto" 按宿主能力选目标；显式指定时原样返回，不做回退。 */
export function resolveTarget(target: "auto" | WasmTarget): WasmTarget {
  return target === "auto" ? (supportsWasmGc() ? "wasm-gc" : "wasm") : target;
}

/** 实例化一个带标量 ABI 的模块，并校验导出与 ABI 版本。 */
export async function instantiateDanAny(source: WasmSource): Promise<ScalarAbi> {
  const resolved = await source;
  const bufferSource =
    typeof Response !== "undefined" && resolved instanceof Response
      ? await resolved.arrayBuffer()
      : (resolved as BufferSource);
  const { instance } = await WebAssembly.instantiate(bufferSource, {});
  const e = instance.exports as Record<string, (...args: number[]) => number | void>;
  for (const name of REQUIRED_EXPORTS) {
    if (typeof e[name] !== "function") {
      throw new Error(`dan-any WASM 模块缺少导出函数 ${name}`);
    }
  }
  const version = e.dan_any_abi_version!() as number;
  if (version !== ABI_VERSION) {
    throw new Error(`dan-any ABI 版本不匹配：期望 ${ABI_VERSION}，模块=${version}`);
  }
  const writeU32 =
    typeof e.dan_any_input_write_u32 === "function" ? e.dan_any_input_write_u32 : undefined;
  const writeU32x8 =
    typeof e.dan_any_input_write_u32x8 === "function" ? e.dan_any_input_write_u32x8 : undefined;
  const readU32 =
    typeof e.dan_any_result_read_u32 === "function" ? e.dan_any_result_read_u32 : undefined;
  return {
    abiVersion: () => version,
    process(request) {
      const reqLen = request.length;
      const cap = e.dan_any_alloc!(reqLen) as number;
      if (cap !== reqLen) {
        throw new Error(`dan-any ABI alloc 失败：期望 ${reqLen}，得到 ${cap}`);
      }
      if (writeU32 && reqLen >= 4) {
        const aligned = reqLen & ~3;
        let i = 0;
        if ((request.byteOffset & 3) === 0) {
          const i32 = new Int32Array(request.buffer, request.byteOffset, aligned >> 2);
          if (writeU32x8) {
            const aligned32 = reqLen & ~31;
            for (; i < aligned32; i += 32) {
              const w = i >> 2;
              writeU32x8(
                i,
                i32[w],
                i32[w + 1],
                i32[w + 2],
                i32[w + 3],
                i32[w + 4],
                i32[w + 5],
                i32[w + 6],
                i32[w + 7],
              );
            }
          }
          for (; i < aligned; i += 4) {
            writeU32(i, i32[i >> 2]);
          }
        } else {
          const dv = new DataView(request.buffer, request.byteOffset, reqLen);
          if (writeU32x8) {
            const aligned32 = reqLen & ~31;
            for (; i < aligned32; i += 32) {
              writeU32x8(
                i,
                dv.getInt32(i, true),
                dv.getInt32(i + 4, true),
                dv.getInt32(i + 8, true),
                dv.getInt32(i + 12, true),
                dv.getInt32(i + 16, true),
                dv.getInt32(i + 20, true),
                dv.getInt32(i + 24, true),
                dv.getInt32(i + 28, true),
              );
            }
          }
          for (; i < aligned; i += 4) {
            writeU32(i, dv.getInt32(i, true));
          }
        }
        for (; i < reqLen; i++) {
          e.dan_any_input_write_byte!(i, request[i]);
        }
      } else {
        for (let i = 0; i < reqLen; i++) {
          e.dan_any_input_write_byte!(i, request[i]);
        }
      }
      try {
        const status = e.dan_any_process!(reqLen) as number;
        if (status !== 0) throw new Error(`dan-any ABI 传输失败：${status}`);
        const len = e.dan_any_result_len!() as number;
        const out = new Uint8Array(len);
        if (readU32 && len >= 4) {
          const aligned = len & ~3;
          const i32 = new Int32Array(out.buffer, 0, aligned >> 2);
          for (let w = 0, i = 0; i < aligned; i += 4, w++) {
            i32[w] = readU32(i) as number;
          }
          for (let i = aligned; i < len; i++) {
            out[i] = e.dan_any_result_read_byte!(i) as number;
          }
        } else {
          for (let i = 0; i < len; i++) {
            out[i] = e.dan_any_result_read_byte!(i) as number;
          }
        }
        return out;
      } finally {
        e.dan_any_release!();
      }
    },
    release() {
      e.dan_any_release!();
    },
  };
}
