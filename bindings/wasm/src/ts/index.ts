// @ani-uni/dan-any（WASM）：full 组合包（核心 + 全部内置适配器与插件）。
// 初始化是异步的；createClient() 之后的使用方式与 JS 包 @dan-uni/dan-any 一致。

import { toBinary, fromBinary } from "@bufbuild/protobuf";
import { createDanAnyClient } from "../../../npm-shared/src/client.js";
import {
  buildBundleBytesFromRecords,
  buildBundleFromRecords,
  type BundleRecordInput,
  type CreateBundleFromRecordsOptions,
} from "../../../npm-shared/src/bundle-records.js";
import { DanmakuBundleSchema, type DanmakuBundle } from "./gen/dan_any/v3/bundle_pb.js";
import { DanmakuSchema, type Danmaku } from "./gen/dan_any/v3/danmaku_pb.js";
import { DigestSchema, type Digest } from "./gen/dan_any/v3/common_pb.js";
import type { DanAnyClient } from "../../../npm-shared/src/types.js";
import {
  callComponentSync,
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

/** 计算单条 Danmaku 的规范语义 SHA-256 content_digest（序列化 Digest 字节）。须先 await ready。 */
export function computeContentDigestBytes(danmaku: Danmaku | Uint8Array): Uint8Array {
  const bytes = danmaku instanceof Uint8Array ? danmaku : toBinary(DanmakuSchema, danmaku);
  return callComponentSync("dan_any.core.digest.semantic_digest", bytes);
}

/** 计算单条 Danmaku 的规范语义 SHA-256 content_digest（解码 Digest）。须先 await ready。 */
export function computeContentDigest(danmaku: Danmaku | Uint8Array): Digest {
  return fromBinary(DigestSchema, computeContentDigestBytes(danmaku)) as Digest;
}

/** 为 DanmakuBundle 每条含 data 的记录批量重算 content_digest（序列化字节）。须先 await ready。 */
export function fillBundleDigestsBytes(bundle: DanmakuBundle | Uint8Array): Uint8Array {
  const bytes = bundle instanceof Uint8Array ? bundle : toBinary(DanmakuBundleSchema, bundle);
  return callComponentSync("dan_any.core.digest.fill_bundle_digests", bytes);
}

/** 为 DanmakuBundle 每条含 data 的记录批量重算 content_digest（解码对象）。须先 await ready。 */
export function fillBundleDigests(bundle: DanmakuBundle | Uint8Array): DanmakuBundle {
  return fromBinary(DanmakuBundleSchema, fillBundleDigestsBytes(bundle)) as DanmakuBundle;
}

/** 从普通记录（兼容 LiteRecord）直接构建带规范 OriginMeta 与 SHA-256 content_digest 的序列化 DanmakuBundle。须先 await ready。 */
export function createBundleBytesFromRecords(
  records: readonly BundleRecordInput[],
  options?: CreateBundleFromRecordsOptions,
): Uint8Array {
  return buildBundleBytesFromRecords(records, fillBundleDigestsBytes, options);
}

/** 从普通记录（兼容 LiteRecord）直接构建带规范 OriginMeta 与 SHA-256 content_digest 的 DanmakuBundle。须先 await ready。 */
export function createBundleFromRecords(
  records: readonly BundleRecordInput[],
  options?: CreateBundleFromRecordsOptions,
): DanmakuBundle {
  return buildBundleFromRecords(records, fillBundleDigestsBytes, options);
}

export type { BundleRecordInput, CreateBundleFromRecordsOptions };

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
  type RuntimeProfileOptions,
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
