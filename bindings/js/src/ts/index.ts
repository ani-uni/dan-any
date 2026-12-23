// @dan-uni/dan-any (JS)：直接加载 MoonBit JS 产物，无初始化步骤。

import * as moonbit from "../../moonbit-dist/api.js";
import { toBinary, fromBinary } from "@bufbuild/protobuf";
import { createDanAnyClient, type Transport } from "../../../npm-shared/src/client.js";
import {
  buildBundleBytesFromRecords,
  buildBundleFromRecords,
  type BundleRecordInput,
  type CreateBundleFromRecordsOptions,
} from "../../../npm-shared/src/bundle-records.js";
import { DanmakuBundleSchema, type DanmakuBundle } from "./gen/dan_any/v3/bundle_pb.js";
import { DanmakuSchema, type Danmaku } from "./gen/dan_any/v3/danmaku_pb.js";
import { DigestSchema, type Digest } from "./gen/dan_any/v3/common_pb.js";
import type {
  ComponentHandler,
  DanAnyClient,
  EnvOptionsInit,
} from "../../../npm-shared/src/types.js";

const transport: Transport = {
  abiVersion: () => moonbit.dan_any_js_abi_version() as number,
  process: (request) => moonbit.dan_any_js_process(request) as Uint8Array,
  fillBundleDigests: (bytes) => moonbit.dan_any_fill_bundle_digests(bytes) as Uint8Array,
  registerComponent: (id, handler: ComponentHandler) => {
    // MoonBit JS 后端：(Bytes, UInt64) -> Bytes? 映射为 (Uint8Array, bigint) -> Uint8Array | undefined。
    // 直接传递 (payload, seed)，无二进制分帧。
    moonbit.dan_any_register_component(id, handler as never);
  },
};

/** 创建 JS 版 client（同步，无需 await）。 */
export function createClient(options?: EnvOptionsInit): DanAnyClient {
  return createDanAnyClient(transport, options);
}

/** 默认 client（JS 版无异步初始化，直接可用）。 */
export const danAny: DanAnyClient = createClient();

/** 计算单条 Danmaku 的规范语义 SHA-256 content_digest（序列化 Digest 字节）。 */
export function computeContentDigestBytes(danmaku: Danmaku | Uint8Array): Uint8Array {
  const bytes = danmaku instanceof Uint8Array ? danmaku : toBinary(DanmakuSchema, danmaku);
  return moonbit.dan_any_semantic_digest(bytes) as Uint8Array;
}

/** 计算单条 Danmaku 的规范语义 SHA-256 content_digest（解码 Digest）。 */
export function computeContentDigest(danmaku: Danmaku | Uint8Array): Digest {
  return fromBinary(DigestSchema, computeContentDigestBytes(danmaku)) as Digest;
}

/** 为 DanmakuBundle 每条含 data 的记录批量重算 content_digest（序列化字节）。 */
export function fillBundleDigestsBytes(bundle: DanmakuBundle | Uint8Array): Uint8Array {
  const bytes = bundle instanceof Uint8Array ? bundle : toBinary(DanmakuBundleSchema, bundle);
  return moonbit.dan_any_fill_bundle_digests(bytes) as Uint8Array;
}

/** 为 DanmakuBundle 每条含 data 的记录批量重算 content_digest（解码对象）。 */
export function fillBundleDigests(bundle: DanmakuBundle | Uint8Array): DanmakuBundle {
  return fromBinary(DanmakuBundleSchema, fillBundleDigestsBytes(bundle)) as DanmakuBundle;
}

/** 从普通记录（兼容 LiteRecord）直接构建带规范 OriginMeta 与 SHA-256 content_digest 的序列化 DanmakuBundle。 */
export function createBundleBytesFromRecords(
  records: readonly BundleRecordInput[],
  options?: CreateBundleFromRecordsOptions,
): Uint8Array {
  return buildBundleBytesFromRecords(records, fillBundleDigestsBytes, options);
}

/** 从普通记录（兼容 LiteRecord）直接构建带规范 OriginMeta 与 SHA-256 content_digest 的 DanmakuBundle。 */
export function createBundleFromRecords(
  records: readonly BundleRecordInput[],
  options?: CreateBundleFromRecordsOptions,
): DanmakuBundle {
  return buildBundleFromRecords(records, fillBundleDigestsBytes, options);
}

export type { BundleRecordInput, CreateBundleFromRecordsOptions };

/** 已完成的 Promise：与 WASM 包的 ready 用法一致（await ready 在两边都能跑）。 */
export { ready } from "../../../npm-shared/src/ready.js";

export {
  createDanAnyClient,
  encodeEnvRequest,
  collectAutoEnv,
  type Transport,
} from "../../../npm-shared/src/client.js";
export { DanAnyError, type DanAnyErrorCode } from "../../../npm-shared/src/errors.js";
export type {
  BinaryInput,
  AdapterSelection,
  DetectOptionsInit,
  ImportOptionsInit,
  ExportOptions,
  ConvertOptionsInit,
  AdapterRegistrationInit,
  BatchSummary,
  BatchSummaryInclude,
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
// protobuf 消息 schema（供高级用法）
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
