// full 组合包的加载入口：整个包只有这个文件出现 new URL 字面量，路径相对 dist/ 根目录
// （发布产物是 dist/full-loader.js；打包器可能把本模块提进 dist 根下带 hash 的共享块，位置仍在 dist 根）。
// dist 根、package.json 的 files 与 scripts/build-wasm.sh 的输出位置三者由 interop/wasm-source.test.ts
// 的路径守护绑定。两个表达式必须保持「字符串字面量 + import.meta.url」的字面量写法：
// Vite 据此把 .wasm 处理成带 hash 的资源，提成常量或辅助函数都会让它失效。

import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import { Op, RequestSchema, ResponseSchema } from "./gen/dan_any/abi/v1/abi_pb.js";
import {
  collectAutoEnv,
  createDanAnyClient,
  encodeEnvRequest,
  type Transport,
} from "../../../npm-shared/src/client.js";
import type { DanAnyClient, EnvOptionsInit } from "../../../npm-shared/src/types.js";
import {
  instantiateDanAny,
  loadWasmFrom,
  resolveTarget,
  type ScalarAbi,
  type WasmTarget,
} from "./wasm-source.js";

export type WasmTargetOption = "auto" | WasmTarget;

export interface FullClientOptions extends EnvOptionsInit {
  /** wasm 目标，默认 "auto"：按宿主能力选 wasm-gc，不支持时回退线性内存。 */
  target?: WasmTargetOption;
}

interface Loaded {
  abi: ScalarAbi;
}

/** 惰性 Promise：第一次被等待时才调用 start()，之后复用同一个结果。 */
function lazy<T>(start: () => Promise<T>): Promise<T> {
  let inner: Promise<T> | undefined;
  const trigger = () => (inner ??= start());
  const then: Promise<T>["then"] = (onFulfilled, onRejected) =>
    trigger().then(onFulfilled, onRejected);
  const catch_: Promise<T>["catch"] = (onRejected) => trigger().catch(onRejected);
  const finally_: Promise<T>["finally"] = (onFinally) => trigger().finally(onFinally);
  // 有意做成 thenable：这正是「第一次被等待时才加载」的实现方式。
  // oxlint-disable-next-line unicorn/no-thenable
  return { then, catch: catch_, finally: finally_ } as unknown as Promise<T>;
}

/** 所选目标的 wasm 文件，相对 dist/ 根；两个文件都是按需加载的资源，只会取选中的那个。 */
function fullWasmUrl(target: WasmTarget): URL {
  return target === "wasm-gc"
    ? new URL("../moonbit-dist/full/dan-any-full.gc.wasm", import.meta.url)
    : new URL("../moonbit-dist/full/dan-any-full.wasm", import.meta.url);
}

const loading = new Map<WasmTarget, Promise<Loaded>>();
const settled = new Map<WasmTarget, Loaded>();
let autoTarget: WasmTarget | undefined;

/** ready 对应的目标：整个包只解析一次。 */
function defaultTarget(): WasmTarget {
  return (autoTarget ??= resolveTarget("auto"));
}

/** 加载指定目标的 full 实例；每个目标整个包只加载一次，所有 client 与子路径封装共用。 */
function load(target: WasmTarget): Promise<Loaded> {
  let promise = loading.get(target);
  if (!promise) {
    promise = loadWasmFrom(fullWasmUrl(target))
      .then(instantiateDanAny)
      .then((abi) => {
        // 默认实例带上自动采集的时区环境，子路径的插件调用与 client.plugin 行为一致。
        const env = collectAutoEnv();
        if (env.length > 0) {
          const response = fromBinary(ResponseSchema, abi.process(encodeEnvRequest(env)));
          if (response.status !== 0) throw new Error(`dan-any: env 注入失败 ${response.status}`);
        }
        const loaded = { abi };
        settled.set(target, loaded);
        return loaded;
      });
    loading.set(target, promise);
  }
  return promise;
}

/** full 组合包加载完成的信号；惰性，第一次被等待时才开始加载。 */
export const ready: Promise<void> = lazy(() => load(defaultTarget()).then(() => undefined));

/** 用包内 full 实例创建 client；多次调用共享同一个 wasm 实例。 */
export async function createFullClient(options: FullClientOptions = {}): Promise<DanAnyClient> {
  const { target = "auto", ...envOptions } = options;
  const loaded = await load(resolveTarget(target));
  return createDanAnyClient(transportOf(loaded.abi), envOptions);
}

/** 默认 client：被等待时才创建。 */
export const danAny: Promise<DanAnyClient> = lazy(() => createFullClient());

/** 单一 wasm 通道。内置组件已在 wasm 里，registerComponent 是空操作。 */
export function transportOf(abi: ScalarAbi): Transport {
  return {
    abiVersion: () => abi.abiVersion(),
    process(request) {
      // OP_IMPORT_SET_STORE 让核心按需回调宿主读取字节，wasm 执行中回调不了宿主：
      // 这里直接报清楚，而不是让 wasm 里的适配器报一句莫名的打开失败。
      // Request.op 是 field 1（varint），本 ABI 下 op 值均 < 128，单字节即可读出。
      if (request.length > 1 && request[0] === 0x08 && request[1] === Op.IMPORT_SET_STORE) {
        throw new Error(
          "dan-any: WASM 包不支持宿主 byteStore（需要从 wasm 回调宿主）。请改用 stream.push 逐块推送输入，或使用 JS 包 @dan-uni/dan-any",
        );
      }
      const response = abi.process(request);
      // 「未知组件」的失败响应很短；长响应不必为此解码。
      if (response.length < 256) {
        const resp = fromBinary(ResponseSchema, response);
        if (resp.status === -3 && resp.error?.startsWith("unknown component")) {
          const id = resp.error.slice("unknown component:".length).trim();
          throw new Error(
            "dan-any: 组件 " +
              id +
              " 不在 WASM 包的内置组件里。WASM 包只包含内置适配器与插件；宿主自定义组件请使用 JS 包 @dan-uni/dan-any",
          );
        }
      }
      return response;
    },
    registerComponent() {},
    // 支持 ABI 作业协议：长调用按预算分片，进度随每片响应返回。
    jobs: true,
  };
}

/** ABI 组件帧：u32_be(id_len) + id + u64_be(seed) + payload。 */
export function componentFrame(
  componentId: string,
  payload: Uint8Array,
  seed: bigint = 0n,
): Uint8Array {
  const idBytes = new TextEncoder().encode(componentId);
  const frame = new Uint8Array(4 + idBytes.length + 8 + payload.length);
  const view = new DataView(frame.buffer);
  view.setUint32(0, idBytes.length, false);
  frame.set(idBytes, 4);
  view.setBigUint64(4 + idBytes.length, seed, false);
  frame.set(payload, 4 + idBytes.length + 8);
  return frame;
}

function componentResult(response: Uint8Array): Uint8Array {
  const resp = fromBinary(ResponseSchema, response);
  if (resp.status < 0) {
    throw new Error(`dan-any ABI 错误 ${resp.status}: ${resp.error ?? ""}`);
  }
  if (!resp.componentResult) {
    throw new Error("dan-any: 组件调用未返回 component_result");
  }
  return resp.componentResult;
}

function componentRequest(componentId: string, payload: Uint8Array): Uint8Array {
  return toBinary(
    RequestSchema,
    create(RequestSchema, { op: Op.COMPONENT_CALL, componentId, componentPayload: payload }),
  );
}

/** 经 full 里注册的组件执行一次调用（异步，自动等待加载）。 */
export function callComponent(componentId: string, payload: Uint8Array): Promise<Uint8Array> {
  return load(defaultTarget()).then((loaded) =>
    componentResult(loaded.abi.process(componentRequest(componentId, payload))),
  );
}

/** 同步版本：调用前必须已 await ready。 */
export function callComponentSync(componentId: string, payload: Uint8Array): Uint8Array {
  const loaded = settled.get(defaultTarget());
  if (!loaded) {
    throw new Error("dan-any: WASM 尚未初始化，请先 await ready");
  }
  return componentResult(loaded.abi.process(componentRequest(componentId, payload)));
}
