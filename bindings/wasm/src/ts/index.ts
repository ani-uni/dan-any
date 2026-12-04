// @ani-uni/dan-any (WASM)：标准 WebAssembly.instantiate，除初始化外与 JS 版等效。

import { createDanAnyClient, type Transport } from "../../../npm-shared/src/client.js";
import type {
  ComponentHandler,
  DanAnyClient,
  EnvOptionsInit,
} from "../../../npm-shared/src/types.js";
// 组件回调型 op（detect/import/convert/export）走 MoonBit JS 核心：WASM 线性内存后端
// 仅导出标量 ABI，无法在执行中回调宿主组件；JS 后端由同一 bindings/abi 分发实现，
// 与 WASM 逐字节一致。纯 ABI op 仍使用已加载的 WASM 模块。
import * as moonbitJs from "../../../js/moonbit-dist/api.js";

const ABI_VERSION = 1;

export interface WasmSource {
  bufferSource: BufferSource;
}

/** 把多种来源统一为 BufferSource（只接受数据本体，不把 string 当文件路径）。 */
async function toBufferSource(
  source: BufferSource | Response | Promise<BufferSource | Response>,
): Promise<BufferSource> {
  const resolved = await source;
  if (typeof Response !== "undefined" && resolved instanceof Response) {
    return await resolved.arrayBuffer();
  }
  return resolved as BufferSource;
}

/** 初始化 WASM 模块。返回与 JS 版等效的 DanAnyClient。 */
export async function initDanAny(
  source: BufferSource | Response | Promise<BufferSource | Response>,
  options?: EnvOptionsInit,
): Promise<DanAnyClient> {
  const bufferSource = await toBufferSource(source);
  const { instance } = await WebAssembly.instantiate(bufferSource, {});
  const e = instance.exports as Record<string, (...args: number[]) => number | void>;
  for (const name of [
    "dan_any_abi_version",
    "dan_any_alloc",
    "dan_any_input_write_byte",
    "dan_any_process",
    "dan_any_result_len",
    "dan_any_result_read_byte",
    "dan_any_release",
  ]) {
    if (typeof e[name] !== "function") {
      throw new Error(`dan-any WASM 模块缺少导出函数 ${name}`);
    }
  }
  if ((e.dan_any_abi_version!() as number) !== ABI_VERSION) {
    throw new Error(`dan-any ABI 版本不匹配：期望 ${ABI_VERSION}`);
  }

  // 组件驱动型 op（COMPONENT_CALL=8、STREAM_* 11-16）需要宿主组件回调，
  // 且会话 handle/状态与组件注册都按模块实例隔离；WASM 线性内存后端不提供执行中回调，
  // 这些 op 必须统一走同一 JS 核心实例（与 JS 绑定逐字节一致）。
  const COMPONENT_OPS = new Set([8, 11, 12, 13, 14, 15, 16]);
  const wasmTransport: Transport = {
    abiVersion: () => e.dan_any_abi_version!() as number,
    process(request: Uint8Array) {
      // Request.op 是 field 1（varint）；本 ABI 下 op 值均 < 128，单字节即可读出。
      if (request.length > 0 && request[0] === 0x08 && COMPONENT_OPS.has(request[1])) {
        return moonbitJs.dan_any_js_process(request) as Uint8Array;
      }
      e.dan_any_release!();
      const cap = e.dan_any_alloc!(request.length) as number;
      if (cap !== request.length) {
        throw new Error(`dan-any ABI alloc 失败：期望 ${request.length}，得到 ${cap}`);
      }
      for (let i = 0; i < request.length; i++) {
        e.dan_any_input_write_byte!(i, request[i]);
      }
      const status = e.dan_any_process!(request.length) as number;
      if (status !== 0) throw new Error(`dan-any ABI 传输失败：${status}`);
      const len = e.dan_any_result_len!() as number;
      const out = new Uint8Array(len);
      for (let i = 0; i < len; i++) {
        out[i] = e.dan_any_result_read_byte!(i) as number;
      }
      return out;
    },
    registerComponent(id, handler: ComponentHandler) {
      moonbitJs.dan_any_register_component(id, handler as never);
    },
  };
  // 组件类 op 由 JS 核心处理，env 也必须注入到 JS 核心，否则插件读不到宿主时区。
  const jsCoreTransport: Transport = {
    abiVersion: () => moonbitJs.dan_any_js_abi_version() as number,
    process: (request) => moonbitJs.dan_any_js_process(request) as Uint8Array,
    registerComponent: (id, handler) => moonbitJs.dan_any_register_component(id, handler as never),
  };
  return createDanAnyClient([wasmTransport, jsCoreTransport], options);
}

/** 默认 WASM 模块来源（打包进 npm 包）；可用 initDanAny 覆盖。 */
export async function createWasmClient(
  source?: Parameters<typeof initDanAny>[0],
  options?: EnvOptionsInit,
): Promise<DanAnyClient> {
  if (source !== undefined) return initDanAny(source, options);
  const url = new URL("../../moonbit-dist/dan-any.wasm", import.meta.url);
  return initDanAny(fetch(url), options);
}

export {
  createDanAnyClient,
  collectAutoEnv,
  encodeEnvRequest,
  type Transport,
} from "../../../npm-shared/src/client.js";
export type {
  BinaryInput,
  AdapterSelection,
  DetectOptionsInit,
  ImportOptionsInit,
  ConvertOptionsInit,
  AdapterRegistrationInit,
  ComponentHandler,
  ComponentModule,
  DanAnyClient,
  EnvEntryInit,
  EnvOptionsInit,
} from "../../../npm-shared/src/types.js";
export { normalizeInput, normalizeInputSync } from "../../../npm-shared/src/io.js";
export { create, toBinary, fromBinary, createRegistry, type Message } from "@bufbuild/protobuf";
export * from "../../../npm-shared/src/gen/dan_any/abi/v1/abi_pb.js";
export * as v3 from "../../../npm-shared/src/gen/dan_any/v3/bundle_pb.js";
export * as plugin from "../../../npm-shared/src/gen/dan_any/v3/plugin_pb.js";
export * as parser from "../../../npm-shared/src/gen/dan_any/parser/v1/parser_pb.js";

// 宿主编排：多作业并行 / 无 Worker 顺序回退。
export { runJobsParallel, concatOutputs } from "../../../npm-shared/src/parallel.js";
export type {
  ParallelMode,
  ParallelJob,
  ParallelOptions,
} from "../../../npm-shared/src/parallel.js";
export type { DanAnyStream, StreamOptionsInit } from "../../../npm-shared/src/types.js";

// WASM 多实例编排（每作业一个独立线性内存实例）。
export { createWasmInstancePool, runOnWasmPool } from "./instance-pool.js";
export type { WasmInstance, WasmInstancePoolOptions } from "./instance-pool.js";
