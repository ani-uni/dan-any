// full 组合包的加载入口：整个包只有这个文件出现 new URL 字面量，路径相对 dist/ 根目录
// （发布产物是 dist/full-loader.js；打包器可能把本模块提进 dist 根下带 hash 的共享块，位置仍在 dist 根）。
// dist 根、package.json 的 files 与 scripts/build-wasm.sh 的输出位置三者由 interop/wasm-source.test.ts
// 的路径守护绑定。两个表达式必须保持「字符串字面量 + import.meta.url」的字面量写法：
// Vite 据此把 .wasm 处理成带 hash 的资源，提成常量或辅助函数都会让它失效。

import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  AbiStatus,
  RequestSchema,
  ResponseSchema,
  ComponentCallRequestSchema,
} from "./gen/dan_any/abi/v1/abi_pb.js";
import {
  collectAutoEnv,
  createDanAnyClient,
  encodeEnvRequest,
  type Transport,
} from "../../../npm-shared/src/client.js";
import { DanAnyError } from "../../../npm-shared/src/errors.js";
import type { DanAnyClient, EnvOptionsInit } from "../../../npm-shared/src/types.js";
import { adapterCatalog } from "./exports/adapters/catalog/index.js";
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

function carrierOfPath(npmPath: string): string {
  const tail = npmPath.split("/").slice(2).join("-");
  if (tail === "v2-pb") return "binpb";
  if (tail === "v3-bundle") return "bundle";
  if (tail === "v2-json" || tail === "json-up") return "json";
  if (tail === "pb-bstar" || tail === "pb-command") return "pb";
  return tail || "unknown";
}

/** full 包内置的全部适配器注册信息（零样板：detect/import/export 开箱即用）。 */
const builtinAdapters = adapterCatalog.map((entry) => ({
  id: entry.adapterId,
  componentId: entry.adapterId,
  detectComponentId: `${entry.adapterId}:detect`,
  exportComponentId: `${entry.adapterId}:export`,
  platform: entry.npmPath.split("/")[1] ?? "unknown",
  carrier: carrierOfPath(entry.npmPath),
  extensions: entry.extensions,
  mimes: entry.mimes,
  canDetect: true,
  canImport: true,
  canExport: entry.canExport,
}));

/** 加载指定目标的 full 实例；每个目标整个包只加载一次，所有 client 与子路径封装共用。 */
function load(target: WasmTarget): Promise<Loaded> {
  let promise = loading.get(target);
  if (!promise) {
    promise = loadWasmFrom(fullWasmUrl(target))
      .then(instantiateDanAny)
      .then((abi) => {
        // 默认实例带上自动采集的时区环境，子路径的插件调用与 client.plugin 行为一致。
        injectEnv(abi);
        const loaded: Loaded = { abi };
        settled.set(target, loaded);
        return loaded;
      });
    loading.set(target, promise);
  }
  return promise;
}

/** 注入宿主时区环境（全部 transport 共用一次即可，这里 full 只有一条通道）。 */
function injectEnv(abi: ScalarAbi): void {
  const env = collectAutoEnv();
  if (env.length > 0) {
    const response = fromBinary(ResponseSchema, abi.process(encodeEnvRequest(env)));
    if (response.status !== AbiStatus.OK) {
      throw new DanAnyError(`dan-any: env 注入失败 ${response.status}`, response.status, {
        phase: "envSet",
      });
    }
  }
}

/** full 组合包加载完成的信号；惰性，第一次被等待时才开始加载。 */
export const ready: Promise<void> = lazy(() => load(defaultTarget()).then(() => undefined));

/** 用包内 full 实例创建 client；多次调用共享同一个 wasm 实例。 */
export async function createFullClient(options: FullClientOptions = {}): Promise<DanAnyClient> {
  const { target = "auto", ...envOptions } = options;
  const loaded = await load(resolveTarget(target));
  return createDanAnyClient(transportOf(loaded.abi), {
    ...envOptions,
    builtinAdapters: envOptions.builtinAdapters ?? builtinAdapters,
  });
}

/** 默认 client：被等待时才创建。 */
export const danAny: Promise<DanAnyClient> = lazy(() => createFullClient());

/** WASM 实例单一通道。内置组件已在 wasm 里，registerComponent 是空操作。 */
export function transportOf(abi: ScalarAbi): Transport {
  return {
    abiVersion: () => abi.abiVersion(),
    process(request) {
      // streamSetStore 请求很短（仅含短字符串 storeComponentId）；长请求不必为此解码。
      if (request.length < 256 && hasStreamSetStore(request)) {
        throw new DanAnyError(
          "dan-any: WASM 包不支持宿主 byteStore（需要从 wasm 回调宿主）。请改用 stream.push 逐块推送输入，或使用 JS 包 @dan-uni/dan-any",
          "UNSUPPORTED",
          { phase: "streamSetStore" },
        );
      }
      const response = abi.process(request);
      // 「未知组件」的失败响应很短；长响应不必为此解码。
      if (response.length < 256) {
        const resp = fromBinary(ResponseSchema, response);
        if (
          resp.status === AbiStatus.UNSUPPORTED_OP &&
          resp.error?.startsWith("unknown component")
        ) {
          const id = resp.error.slice("unknown component:".length).trim();
          throw new DanAnyError(
            "dan-any: 组件 " +
              id +
              " 不在 WASM 包的内置组件里。WASM 包只包含内置适配器与插件；宿主自定义组件请使用 JS 包 @dan-uni/dan-any",
            "NOT_REGISTERED",
            { phase: "componentCall", details: { componentId: id } },
          );
        }
      }
      return response;
    },
    registerComponent() {},
    jobs: true,
  };
}

/** 探测一个（可能未解码完整的）Request 是否携带 streamSetStore payload。 */
function hasStreamSetStore(request: Uint8Array): boolean {
  try {
    const req = fromBinary(RequestSchema, request);
    return req.payload.case === "streamSetStore";
  } catch {
    return false;
  }
}

function componentResult(response: Uint8Array): Uint8Array {
  const resp = fromBinary(ResponseSchema, response);
  if (resp.status !== AbiStatus.OK) {
    throw new DanAnyError(`dan-any ABI 错误 ${resp.status}: ${resp.error ?? ""}`, resp.status, {
      phase: "componentCall",
    });
  }
  if (resp.payload.case !== "bytes") {
    throw new DanAnyError("dan-any: 组件调用未返回 bytes payload", "INVALID_INPUT", {
      phase: "componentCall",
    });
  }
  return resp.payload.value.data;
}

function componentRequest(
  componentId: string,
  payload: Uint8Array,
  importSeed: bigint,
  config: Uint8Array = new Uint8Array(0),
): Uint8Array {
  return toBinary(
    RequestSchema,
    create(RequestSchema, {
      wantProgress: false,
      payload: {
        case: "componentCall",
        value: create(ComponentCallRequestSchema, { componentId, payload, importSeed, config }),
      },
    }),
  );
}

/** 经 full 里注册的组件执行一次调用（异步，自动等待加载）。 */
export function callComponent(
  componentId: string,
  payload: Uint8Array,
  seed: bigint = 0n,
  config: Uint8Array = new Uint8Array(0),
): Promise<Uint8Array> {
  return load(defaultTarget()).then((loaded) =>
    componentResult(loaded.abi.process(componentRequest(componentId, payload, seed, config))),
  );
}

/** 同步版本：调用前必须已 await ready。 */
export function callComponentSync(
  componentId: string,
  payload: Uint8Array,
  seed: bigint = 0n,
  config: Uint8Array = new Uint8Array(0),
): Uint8Array {
  const loaded = settled.get(defaultTarget());
  if (!loaded) {
    throw new DanAnyError("dan-any: WASM 尚未初始化，请先 await ready", "UNSUPPORTED", {
      phase: "componentCall",
    });
  }
  return componentResult(loaded.abi.process(componentRequest(componentId, payload, seed, config)));
}
