// 测试用新 ABI v1 helpers：Request oneof 构造 + DanmakuBundle 构造 + Response 解码。
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  AbiStatus,
  RequestSchema,
  ResponseSchema,
  EchoRequestSchema,
  ValidateRequestSchema,
  ComponentCallRequestSchema,
  ImportOpenRequestSchema,
  ImportPushRequestSchema,
  ImportFinishRequestSchema,
  ImportPullRequestSchema,
  ImportCloseRequestSchema,
  StreamOpenRequestSchema,
  StreamPushRequestSchema,
  StreamFinishRequestSchema,
  StreamPullRequestSchema,
  StreamCloseRequestSchema,
  StreamSetStoreRequestSchema,
  WholeImportConfigSchema,
  StreamImportConfigSchema,
  JobStartRequestSchema,
  JobStepRequestSchema,
  JobAbortRequestSchema,
  ProgressQueryRequestSchema,
  EnvSetRequestSchema,
  MergeBundlesRequestSchema,
  BatchSummaryRequestSchema,
  BatchProjectRequestSchema,
  SplitBatchRequestSchema,
  BatchProjectionSchema,
  SplitBatchConfigSchema,
} from "../gen/dan_any/abi/v1/abi_pb.js";
import { DanmakuBundleSchema } from "../gen/dan_any/v3/bundle_pb.js";
import {
  DanmakuRecordSchema,
  DanmakuSchema,
  DanmakuTimeSchema,
  ClassificationSchema,
  AuthorSchema,
} from "../gen/dan_any/v3/danmaku_pb.js";
import { IdentifierSchema } from "../gen/dan_any/v3/common_pb.js";
import { DanmakuContentSchema } from "../gen/dan_any/v3/content_pb.js";
import { AppearanceSchema } from "../gen/dan_any/v3/appearance_pb.js";

export {
  AbiStatus,
  RequestSchema,
  ResponseSchema,
  DanmakuBundleSchema,
};

export type RequestPayload = Parameters<typeof create<typeof RequestSchema>>[1]["payload"];

export function request(payload: RequestPayload, wantProgress = true): Uint8Array {
  return toBinary(RequestSchema, create(RequestSchema, { wantProgress, payload }));
}

export function decodeResponse(bytes: Uint8Array) {
  return fromBinary(ResponseSchema, bytes);
}

export function echo(bundle: Uint8Array, wantProgress = true): Uint8Array {
  return request({ case: "echo", value: create(EchoRequestSchema, { bundle }) }, wantProgress);
}

export function validate(bundle: Uint8Array, wantProgress = true): Uint8Array {
  return request({ case: "validate", value: create(ValidateRequestSchema, { bundle }) }, wantProgress);
}

export function componentCallRequest(componentId: string, payload: Uint8Array, seed = 0n) {
  return create(ComponentCallRequestSchema, { componentId, payload, importSeed: seed });
}

export function componentCall(componentId: string, payload: Uint8Array, seed = 0n, wantProgress = true): Uint8Array {
  return request({
    case: "componentCall",
    value: componentCallRequest(componentId, payload, seed),
  }, wantProgress);
}

export function importOpen(config: Parameters<typeof create<typeof WholeImportConfigSchema>>[1], wantProgress = true): Uint8Array {
  return request({
    case: "importOpen",
    value: create(ImportOpenRequestSchema, { config: create(WholeImportConfigSchema, config) }),
  }, wantProgress);
}

export function importPush(handle: number, chunk: Uint8Array, wantProgress = true): Uint8Array {
  return request({ case: "importPush", value: create(ImportPushRequestSchema, { handle, chunk }) }, wantProgress);
}

export function importFinish(handle: number, wantProgress = true): Uint8Array {
  return request({ case: "importFinish", value: create(ImportFinishRequestSchema, { handle }) }, wantProgress);
}

export function importPull(handle: number, maxBytes = 0, wantProgress = true): Uint8Array {
  return request({ case: "importPull", value: create(ImportPullRequestSchema, { handle, maxBytes }) }, wantProgress);
}

export function importClose(handle: number): Uint8Array {
  return request({ case: "importClose", value: create(ImportCloseRequestSchema, { handle }) }, false);
}

export function streamOpen(config: Parameters<typeof create<typeof StreamImportConfigSchema>>[1], wantProgress = true): Uint8Array {
  return request({
    case: "streamOpen",
    value: create(StreamOpenRequestSchema, { config: create(StreamImportConfigSchema, config) }),
  }, wantProgress);
}

export function streamPush(handle: number, chunk: Uint8Array, wantProgress = true): Uint8Array {
  return request({ case: "streamPush", value: create(StreamPushRequestSchema, { handle, chunk }) }, wantProgress);
}

export function streamFinish(handle: number, wantProgress = true): Uint8Array {
  return request({ case: "streamFinish", value: create(StreamFinishRequestSchema, { handle }) }, wantProgress);
}

export function streamPull(handle: number, maxBytes = 0, wantProgress = true): Uint8Array {
  return request({ case: "streamPull", value: create(StreamPullRequestSchema, { handle, maxBytes }) }, wantProgress);
}

export function streamClose(handle: number): Uint8Array {
  return request({ case: "streamClose", value: create(StreamCloseRequestSchema, { handle }) }, false);
}

export function streamSetStore(storeComponentId: string, wantProgress = true): Uint8Array {
  return request({
    case: "streamSetStore",
    value: create(StreamSetStoreRequestSchema, { storeComponentId }),
  }, wantProgress);
}

export function jobStart(
  target: Parameters<typeof create<typeof JobStartRequestSchema>>[1]["target"],
  budgetUnits = 0,
  wantProgress = true,
): Uint8Array {
  return request({ case: "jobStart", value: create(JobStartRequestSchema, { target, budgetUnits }) }, wantProgress);
}

export function jobStep(jobHandle: number, budgetUnits = 0, wantProgress = true): Uint8Array {
  return request({ case: "jobStep", value: create(JobStepRequestSchema, { jobHandle, budgetUnits }) }, wantProgress);
}

export function jobAbort(jobHandle: number, wantProgress = false): Uint8Array {
  return request({ case: "jobAbort", value: create(JobAbortRequestSchema, { jobHandle }) }, wantProgress);
}

export function progressQuery(wantProgress = true): Uint8Array {
  return request({ case: "progressQuery", value: create(ProgressQueryRequestSchema, {}) }, wantProgress);
}

export function envSet(entries: { key: string; value: Uint8Array }[], wantProgress = true): Uint8Array {
  return request({ case: "envSet", value: create(EnvSetRequestSchema, { entries }) }, wantProgress);
}

export function mergeBundles(bundles: Uint8Array[], dedupe = false, wantProgress = true): Uint8Array {
  return request({
    case: "mergeBundles",
    value: create(MergeBundlesRequestSchema, { bundles, dedupe }),
  }, wantProgress);
}

export function batchSummary(bundle: Uint8Array, wantProgress = true): Uint8Array {
  return request({ case: "batchSummary", value: create(BatchSummaryRequestSchema, { bundle }) }, wantProgress);
}

export function batchProject(bundle: Uint8Array, projection?: Parameters<typeof create<typeof BatchProjectionSchema>>[1], wantProgress = true): Uint8Array {
  return request({
    case: "batchProject",
    value: create(BatchProjectRequestSchema, {
      bundle,
      projection: projection ? create(BatchProjectionSchema, projection) : undefined,
    }),
  }, wantProgress);
}

export function splitBatch(bundle: Uint8Array, config?: Parameters<typeof create<typeof SplitBatchConfigSchema>>[1], wantProgress = true): Uint8Array {
  return request({
    case: "splitBatch",
    value: create(SplitBatchRequestSchema, {
      bundle,
      config: config ? create(SplitBatchConfigSchema, config) : undefined,
    }),
  }, wantProgress);
}

export function mkRecord(id: string, text: string, positionMs: number, digestFill = 1, authorId?: string) {
  return create(DanmakuRecordSchema, {
    id,
    data: create(DanmakuSchema, {
      time: create(DanmakuTimeSchema, { positionMs }),
      author: authorId
        ? create(AuthorSchema, { id: create(IdentifierSchema, { domain: "dan_any", id: authorId }) })
        : undefined,
      classification: create(ClassificationSchema, { tags: [] }),
      appearance: create(AppearanceSchema, { placement: 1 }),
      content: create(DanmakuContentSchema, { body: { case: "text", value: text } }),
    }),
    contentDigest: { algorithm: "sha256", value: new Uint8Array(32).fill(digestFill) },
  });
}

export function mkBundle(records: ReturnType<typeof mkRecord>[]) {
  return create(DanmakuBundleSchema, { records });
}

export function bundleBytes(records: ReturnType<typeof mkRecord>[]): Uint8Array {
  return toBinary(DanmakuBundleSchema, mkBundle(records));
}

/** 从 Response 的 bytes payload 取出数据；非 bytes 抛错。 */
export function bytesPayload(resp: ReturnType<typeof decodeResponse>): Uint8Array {
  if (resp.payload.case !== "bytes") throw new Error(`expected bytes payload, got ${resp.payload.case}`);
  return resp.payload.value.data;
}
