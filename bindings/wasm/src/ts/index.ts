// @ani-uni/dan-any（WASM）：full 组合包（核心 + 全部内置适配器与插件）。
// 初始化是异步的；createClient() 之后的使用方式与 JS 包 @dan-uni/dan-any 一致。

import { createDanAnyClient } from "../../../npm-shared/src/client.js";
import type { DanAnyClient } from "../../../npm-shared/src/types.js";
import {
  createFullClient,
  danAny,
  ready,
  transportOf,
  type FullClientOptions,
} from "./full-loader.js";
import { instantiateDanAny, type WasmSource } from "./wasm-source.js";

export interface ClientOptions extends FullClientOptions {
  /** 自定义 wasm 来源（字节、Response 或二者的 Promise）；传入时不使用包内 full。 */
  wasm?: WasmSource;
}

/** 创建 WASM 版 client（异步：需要初始化 wasm）。await createClient() 在两个包里都能跑。 */
export async function createClient(options: ClientOptions = {}): Promise<DanAnyClient> {
  const { wasm, target, ...envOptions } = options;
  if (wasm !== undefined) {
    // 自定义来源：独立实例，不复用包内 full。
    return createDanAnyClient(transportOf(await instantiateDanAny(wasm)), envOptions);
  }
  return createFullClient({ ...envOptions, target });
}

export { danAny, ready };

export {
  createDanAnyClient,
  collectAutoEnv,
  encodeEnvRequest,
  type Transport,
} from "../../../npm-shared/src/client.js";
export { DanAnyError, type DanAnyErrorCode } from "../../../npm-shared/src/errors.js";
export type { FullClientOptions } from "./full-loader.js";
export type { WasmSource, WasmTarget } from "./wasm-source.js";
export type {
  BinaryInput,
  AdapterSelection,
  DetectOptionsInit,
  ImportOptionsInit,
  ExportOptions,
  ConvertOptionsInit,
  AdapterRegistrationInit,
  BatchSummary,
  BatchProjectionInit,
  ProgressStepUnits,
  ComponentHandler,
  ComponentModule,
  UseModule,
  DanAnyClient,
  ConvertResult,
  EnvEntryInit,
  EnvOptionsInit,
  RunPipelineStepInit,
  RunPipelineDigestMode,
  RunPipelineOptions,
  PipelineStepReportResult,
  RunPipelineResult,
} from "../../../npm-shared/src/types.js";
export {
  supportsWasmGc,
  detectWasmCapability,
  detectRuntimeProfile,
  isMemoryUnderPressure,
  selectRecommendedBackend,
  type WasmCapability,
  type HostTier,
  type RuntimeKind,
  type RuntimeProfile,
  type BackendSelectionInput,
} from "../../../npm-shared/src/runtime.js";
export { normalizeInput, normalizeInputSync } from "../../../npm-shared/src/io.js";
export { create, toBinary, fromBinary, createRegistry, type Message } from "@bufbuild/protobuf";
export * from "../../../npm-shared/src/gen/dan_any/abi/v1/abi_pb.js";
export {
  ProgressStateSchema,
  ProgressOperation,
  ProgressPhase,
  ProgressUnit,
  type ProgressState,
} from "../../../npm-shared/src/gen/dan_any/v3/progress_pb.js";
export * as progress from "../../../npm-shared/src/gen/dan_any/v3/progress_pb.js";
export * as v3 from "../../../npm-shared/src/gen/dan_any/v3/bundle_pb.js";
export * as ass from "../../../npm-shared/src/gen/dan_any/v3/ass_pb.js";
export * as adapterOptions from "../../../npm-shared/src/gen/dan_any/v3/adapter_options_pb.js";
export * as curation from "../../../npm-shared/src/gen/dan_any/v3/curation_pb.js";
export * as detaolu from "../../../npm-shared/src/gen/dan_any/v3/detaolu_pb.js";
export * as scriptConvert from "../../../npm-shared/src/gen/dan_any/v3/script_convert_pb.js";
export * as timeline from "../../../npm-shared/src/gen/dan_any/v3/timeline_pb.js";
export * as transform from "../../../npm-shared/src/gen/dan_any/v3/transform_pb.js";
export * as watermark from "../../../npm-shared/src/gen/dan_any/v3/watermark_pb.js";
export * as nativeDowngrade from "../../../npm-shared/src/gen/dan_any/v3/native_downgrade_pb.js";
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
