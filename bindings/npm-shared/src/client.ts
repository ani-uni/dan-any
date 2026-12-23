// DanAnyClient：JS 与 WASM 共用。唯一差异是注入的 Transport（初始化时决定）。

import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  AbiStatus,
  RequestSchema,
  ResponseSchema,
  SummarySection,
  SplitMode,
  ImportAttachment,
  AdapterRegistrationSchema,
  WholeImportConfigSchema,
  StreamImportConfigSchema,
  ComponentCallRequestSchema,
  EnvSetRequestSchema,
  JobStartRequestSchema,
  ValidateRequestSchema,
  MergeBundlesRequestSchema,
  BatchSummaryRequestSchema,
  BatchProjectionSchema,
  BatchProjectRequestSchema,
  SplitBatchConfigSchema,
  SplitBatchRequestSchema,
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
  ProgressQueryRequestSchema,
  JobStepRequestSchema,
  JobAbortRequestSchema,
  NormalizeInputRequestSchema,
  PipelineDigestMode,
  PluginPipelineStepSchema,
  RunPipelineRequestSchema,
} from "./gen/dan_any/abi/v1/abi_pb.js";
import {
  DetectOptionsSchema,
  SourceHintSchema,
  Codec,
} from "./gen/dan_any/parser/v1/parser_pb.js";
import { DanmakuBundleSchema } from "./gen/dan_any/v3/bundle_pb.js";
import { EnvEntrySchema } from "./gen/dan_any/v3/common_pb.js";
import {
  ProgressOperation,
  ProgressPhase,
  ProgressUnit,
  ProgressStateSchema,
} from "./gen/dan_any/v3/progress_pb.js";
import type { ProgressState } from "./gen/dan_any/v3/progress_pb.js";
import {
  PluginRequestSchema,
  PluginResponseSchema,
  PluginStatus,
  type PluginResponse,
} from "./gen/dan_any/v3/plugin_pb.js";
import { DanAnyError } from "./errors.js";
import type { DetectResult } from "./gen/dan_any/parser/v1/parser_pb.js";
import type { DanmakuBundle } from "./gen/dan_any/v3/bundle_pb.js";
import type {
  AdapterRegistrationInit,
  AdapterSelection,
  BinaryInput,
  ComponentHandler,
  ComponentModule,
  ConvertOptionsInit,
  ConvertResult,
  DanAnyClient,
  DanAnyStream,
  DetectOptionsInit,
  EnvEntryInit,
  EnvOptionsInit,
  ImportOptionsInit,
  ProgressStepUnits,
  StreamOptionsInit,
  UseModule,
} from "./types.js";
import { normalizeInput } from "./io.js";
import {
  buildBundleBytesFromRecords,
  buildBundleFromRecords,
} from "./bundle-records.js";

/** 传输层：JS 直接调用 MoonBit JS 产物；WASM 走 loader + 标量 ABI。 */
export interface Transport {
  abiVersion(): number;
  process(request: Uint8Array): Uint8Array;
  registerComponent(id: string, handler: ComponentHandler): void;
  /** 可选字节级批量 content_digest 补齐入口（JS 直调 MoonBit；缺省回退 ABI componentCall）。 */
  fillBundleDigests?: (bundleBytes: Uint8Array) => Uint8Array;
  /** 是否支持 ABI 作业协议（WASM 宿主：jobStart/jobStep）。 */
  jobs?: boolean;
}

type ResponseMessage = ReturnType<typeof fromBinary<typeof ResponseSchema>>;

const CODEC_MAP: Record<string, Codec> = {
  unknown: Codec.UNKNOWN,
  none: Codec.NONE,
  gzip: Codec.GZIP,
  zlib: Codec.ZLIB,
  deflate: Codec.DEFLATE,
  brotli: Codec.BROTLI,
};

const ADAPTER_PREFIX = "dan_any.adapter.";
const TRANSFORMER_PREFIX = "dan_any.transformer.";

/** 归一为规范 adapter id；接受全 id / slug / 旧 transformer id。 */
function canonicalAdapterId(value: string): string {
  if (value.startsWith(ADAPTER_PREFIX)) return value;
  if (value.startsWith(TRANSFORMER_PREFIX)) return ADAPTER_PREFIX + value.slice(TRANSFORMER_PREFIX.length);
  return ADAPTER_PREFIX + value;
}

/** 归一为导出组件 key：内部导出组件是 `${adapterId}:export`。 */
function exportComponentKey(value: string): string {
  return canonicalAdapterId(value) + ":export";
}

/** 导出状态帧：0x01 + payload = 成功，0x00 + utf8(error) = 失败。 */
function frameExportOk(payload: Uint8Array): Uint8Array {
  const out = new Uint8Array(payload.length + 1);
  out[0] = 1;
  out.set(payload, 1);
  return out;
}

function frameExportError(message: string): Uint8Array {
  const bytes = new TextEncoder().encode(message);
  const out = new Uint8Array(bytes.length + 1);
  out[0] = 0;
  out.set(bytes, 1);
  return out;
}

function unpackExportFrame(frame: Uint8Array, componentId: string): Uint8Array {
  if (frame.length > 0 && frame[0] === 1) return frame.slice(1);
  if (frame.length > 0 && frame[0] === 0) {
    const message = new TextDecoder().decode(frame.subarray(1)) || "export failed";
    throw new DanAnyError(message, AbiStatus.CONVERT_ERROR, {
      phase: "export",
      details: { componentId },
    });
  }
  return frame;
}

function isUnknownComponentError(error: unknown): boolean {
  if (!(error instanceof DanAnyError)) return false;
  return error.code === "NOT_REGISTERED" || error.code === AbiStatus.UNSUPPORTED_OP;
}

/** 业务状态检查：非成功/非进行中/非校验问题一律抛结构化错误。 */
function statusOf(
  response: Uint8Array,
  observe?: (resp: ResponseMessage) => void,
  phase?: string,
): ResponseMessage {
  const resp = fromBinary(ResponseSchema, response);
  observe?.(resp);
  if (
    resp.status !== AbiStatus.OK &&
    resp.status !== AbiStatus.VALIDATION_ISSUES &&
    resp.status !== AbiStatus.IN_PROGRESS
  ) {
    throw new DanAnyError(
      `dan-any ABI 错误 ${resp.status}: ${resp.error ?? ""}`,
      resp.status,
      { phase, details: resp.error },
    );
  }
  return resp;
}

function bundleBytes(bundle: DanmakuBundle | Uint8Array): Uint8Array {
  return bundle instanceof Uint8Array
    ? bundle
    : toBinary(DanmakuBundleSchema, bundle);
}

/** 插件 config/batch：必须是按插件 schema 编码的 protobuf 二进制；拒绝普通对象。 */
function pluginPayloadBytes(value: unknown, label: string): Uint8Array {
  if (!(value instanceof Uint8Array)) {
    throw new DanAnyError(
      `dan-any 插件 ${label} 必须是 Uint8Array（按插件 proto 用 toBinary 编码）`,
      "INVALID_INPUT",
    );
  }
  return value;
}

function buildDetectOptions(init?: DetectOptionsInit, filename?: string) {
  if (!init && !filename) return undefined;
  const sourceHint = create(SourceHintSchema, {
    filename: init?.filename ?? filename,
    url: init?.url,
    contentType: init?.contentType,
    contentEncoding: init?.contentEncoding,
  });
  return create(DetectOptionsSchema, {
    sourceHint,
    platformHint: init?.platformHint,
    adapterId: init?.adapterId,
    codecHint: init?.codecHint ? CODEC_MAP[init.codecHint] : undefined,
    allowSlow: init?.allowSlow,
  });
}

function buildRegistration(r: AdapterRegistrationInit) {
  return create(AdapterRegistrationSchema, {
    id: canonicalAdapterId(r.id),
    componentId: r.componentId ?? canonicalAdapterId(r.id),
    version: r.version ?? "",
    platform: r.platform ?? "unknown",
    carrier: r.carrier ?? "unknown",
    formatVersion: r.formatVersion,
    source: r.source,
    canDetect: r.canDetect ?? false,
    canImport: r.canImport ?? false,
    canExport: r.canExport ?? false,
    detectComponentId: r.detectComponentId ?? `${canonicalAdapterId(r.id)}:detect`,
    exportComponentId: r.exportComponentId ?? exportComponentKey(r.id),
  });
}

/** 采集宿主时区环境：JS 后端用 Intl/Temporal，偏移用 Date。 */
export function collectAutoEnv(): EnvEntryInit[] {
  const entries: EnvEntryInit[] = [];
  if (typeof Intl !== "undefined" && typeof Intl.DateTimeFormat === "function") {
    try {
      const tz = Intl.DateTimeFormat().resolvedOptions().timeZone;
      if (tz) entries.push({ key: "TZ", value: tz });
    } catch { /* 宿主不支持时跳过 */ }
  }
  if (typeof Date !== "undefined") {
    entries.push({ key: "TZ_OFFSET_SECONDS", value: String(-new Date().getTimezoneOffset() * 60) });
  }
  return entries;
}

function encodeEnvEntry(entry: EnvEntryInit) {
  const value = typeof entry.value === "string" ? new TextEncoder().encode(entry.value) : entry.value;
  return create(EnvEntrySchema, { key: entry.key, value });
}

/** 构造 EnvSet Request 字节；供 WASM 实例池等无客户端包装的调用方注入 env。 */
export function encodeEnvRequest(entries: EnvEntryInit[]): Uint8Array {
  return toBinary(
    RequestSchema,
    create(RequestSchema, {
      wantProgress: true,
      payload: {
        case: "envSet",
        value: create(EnvSetRequestSchema, { entries: entries.map(encodeEnvEntry) }),
      },
    }),
  );
}

/** 从 component_info() 的 "id|platform|carrier" 推导注册元数据。 */
function registrationFromModule(id: string, component: ComponentModule): AdapterRegistrationInit {
  let derivedId = id;
  let platform = "unknown";
  let carrier = "unknown";
  if (component.component_info) {
    try {
      const parts = new TextDecoder().decode(component.component_info()).split("|");
      if (parts.length >= 3) {
        if (!derivedId) derivedId = parts[0];
        platform = parts[1] || "unknown";
        carrier = parts[2] || "unknown";
      }
    } catch { /* component_info 解析失败不影响注册 */ }
  }
  const canonical = canonicalAdapterId(derivedId);
  return {
    id: canonical,
    componentId: canonical,
    detectComponentId: component.component_detect ? `${canonical}:detect` : "",
    exportComponentId: component.component_export ? exportComponentKey(canonical) : "",
    platform,
    carrier,
    canDetect: !!component.component_detect,
    canImport: !!component.component_import,
    canExport: !!component.component_export,
  };
}

/** 从 component_manifest() 推导插件 id。 */
function pluginIdFromModule(id: string, component: ComponentModule): string {
  if (id.startsWith("dan_any.plugin.")) return id;
  if (component.component_info) {
    try {
      const first = new TextDecoder().decode(component.component_info()).split("|")[0];
      if (first?.startsWith("dan_any.plugin.")) return first;
    } catch { /* 回退到传入 id */ }
  }
  return id;
}

/** 创建共用 client。transport 由 JS/WASM 初始化路径注入；多个 transport 时 env 对每个都注入。 */
export function createDanAnyClient(
  transports: Transport | Transport[],
  options?: EnvOptionsInit,
): DanAnyClient {
  const transportList = Array.isArray(transports) ? transports : [transports];
  const transport = transportList[0];
  const pluginModules = new Map<string, ComponentModule>();
  const exportModules = new Map<string, ComponentModule>();
  const importModules = new Map<string, ComponentModule>();
  const downgradeHandlers = new Map<string, (bytes: Uint8Array) => Uint8Array>();
  const addDowngradeHandler = (
    platform: string,
    handler: (bytes: Uint8Array) => Uint8Array,
  ): void => {
    if (!platform) return;
    downgradeHandlers.set(platform, handler);
  };
  const weightFormulaProfiles = new Map<string, Uint8Array>();
  const addWeightFormulaProfile = (
    platform: string,
    profile: Uint8Array | (() => Uint8Array),
  ): void => {
    if (!platform) return;
    const bytes = typeof profile === "function" ? profile() : profile;
    if (bytes.length > 0) {
      weightFormulaProfiles.set(platform, bytes);
    }
  };
  /** 已注册适配器（id → 注册元数据）；detect/import/export/convert 默认取全部。 */
  const registeredAdapters = new Map<string, AdapterRegistrationInit>();
  let envSnapshot: EnvEntryInit[] = [];
  let lastProgress: ProgressState | undefined;
  let bridgedProgress: ProgressState | undefined;
  const progressListeners = new Set<(state: ProgressState) => void>();
  const lastRevision = new Map<string, bigint>();
  let suppressMainProgress = 0;
  const observe = (resp: { progressState?: ProgressState }, source = "main"): void => {
    const state = resp.progressState;
    if (!state) return;
    if (source === "main" && suppressMainProgress > 0) return;
    if (state.operation === 0) return;
    const previous = lastRevision.get(source);
    if (previous !== undefined && state.revision <= previous) return;
    lastRevision.set(source, state.revision);
    lastProgress = state;
    for (const listener of progressListeners) listener(state);
  };
  const resolveBudget = (
    requested: ProgressStepUnits | undefined,
    total: number,
    kind: "records" | "batches",
  ): number => {
    if (typeof requested === "number") return Math.max(1, Math.trunc(requested));
    if (kind === "batches") return Math.max(1, Math.ceil(total / 200));
    return total > 20000 ? Math.max(100, Math.ceil(total / 200)) : 100;
  };

  /** 组装 Request：统一走 payload oneof。 */
  const request = (
    payload: Parameters<typeof create<typeof RequestSchema>>[1]["payload"],
    wantProgress = true,
  ): Uint8Array => toBinary(RequestSchema, create(RequestSchema, { wantProgress, payload }));

  /** 发送 Request 并做业务状态检查。 */
  const send = (
    payload: Parameters<typeof create<typeof RequestSchema>>[1]["payload"],
    phase?: string,
    wantProgress = true,
  ): ResponseMessage => statusOf(transport.process(request(payload, wantProgress)), observe, phase);

  /** ABI 作业循环：jobStart 已启动，IN_PROGRESS → jobStep，异常时 abort。 */
  const runJobLoop = (
    initial: ResponseMessage,
    requestedBudget: ProgressStepUnits | undefined,
    emit: () => void,
    kind: "records" | "batches" = "records",
  ): ResponseMessage => {
    let resp = initial;
    let budget = typeof requestedBudget === "number"
      ? Math.max(1, Math.trunc(requestedBudget))
      : 100;
    try {
      while (resp.status === AbiStatus.IN_PROGRESS) {
        emit();
        if (typeof requestedBudget !== "number") {
          const total = Number(resp.progressState?.total ?? 0n);
          if (total > 0) budget = resolveBudget("auto", total, kind);
        }
        const handle = resp.payload.case === "jobProgress"
          ? resp.payload.value.jobHandle
          : 0;
        resp = statusOf(
          transport.process(request({
            case: "jobStep",
            value: create(JobStepRequestSchema, { jobHandle: handle, budgetUnits: budget }),
          })),
          observe,
        );
      }
    } catch (error) {
      if (resp.payload.case === "jobProgress") {
        try {
          transport.process(request({
            case: "jobAbort",
            value: create(JobAbortRequestSchema, { jobHandle: resp.payload.value.jobHandle }),
          }, false));
        } catch { /* 忽略清理失败 */ }
      }
      throw error;
    }
    return resp;
  };

  /** 取 Response 的 bytes payload；非 bytes 或空视为错误。 */
  const bytesOf = (resp: ResponseMessage, label: string): Uint8Array => {
    if (resp.payload.case !== "bytes") {
      throw new DanAnyError(`dan-any: ${label} 未返回 bytes payload`, "INVALID_INPUT");
    }
    return resp.payload.value.data;
  };

  const effectiveAdapters = (provided?: AdapterRegistrationInit[]): AdapterRegistrationInit[] =>
    provided && provided.length > 0 ? provided : Array.from(registeredAdapters.values());

  /** Whole 导入会话：importOpen → importPush* → importFinish(/jobStep) → importPull* → importClose。 */
  const runImportSession = async (
    input: BinaryInput,
    adapter: string,
    options?: ImportOptionsInit,
  ): Promise<Uint8Array> => {
    bridgedProgress = undefined;
    const adapterId = canonicalAdapterId(adapter);
    const { bytes, filename } = await normalizeInput(input);
    const total = options?.totalBytes ?? bytes.length;
    const seed = options?.seed ?? 0n;
    const regs = effectiveAdapters(options?.adapters);
    if (regs.length === 0) {
      regs.push({
        id: adapterId,
        componentId: adapterId,
        detectComponentId: `${adapterId}:detect`,
        exportComponentId: exportComponentKey(adapterId),
        platform: "unknown",
        carrier: "unknown",
        canImport: true,
        canDetect: true,
      });
    }
    const registrations = regs.map(buildRegistration);
    const createdAtMs = options?.createdAtMs ?? 0n;
    const attachment = options?.attachment === "original"
      ? ImportAttachment.ORIGINAL
      : options?.attachment === "normalized"
        ? ImportAttachment.NORMALIZED
        : ImportAttachment.NONE;
    const sourceFilename = options?.filename ?? filename;
    const config = create(WholeImportConfigSchema, {
      adapterId,
      sourceFilename,
      codec: options?.codecHint ? CODEC_MAP[options.codecHint] : undefined,
      jobIndex: options?.jobIndex ?? 0,
      totalBytes: BigInt(Math.trunc(total)),
      attachment,
      dedupe: options?.dedupe ?? false,
      createdAtMs,
      importSeed: seed,
      adapterConfig: options?.config ?? new Uint8Array(0),
    });
    const opened = send({
      case: "importOpen",
      value: create(ImportOpenRequestSchema, { config }),
    }, "importOpen");
    if (opened.payload.case !== "sessionOpen") {
      throw new DanAnyError("dan-any: importOpen 未返回 sessionOpen", "INVALID_INPUT", { phase: "importOpen" });
    }
    const handle = opened.payload.value.handle;
    try {
      const chunkSize = Math.max(1, options?.chunkSize ?? 64 * 1024);
      let read = 0;
      for (let off = 0; off < bytes.length; off += chunkSize) {
        const chunk = bytes.subarray(off, Math.min(off + chunkSize, bytes.length));
        send({
          case: "importPush",
          value: create(ImportPushRequestSchema, { handle, chunk }),
        });
        read = off + chunk.length;
        options?.onProgress?.({
          readBytes: read,
          totalBytes: total,
          ratio: total > 0 ? read / total : undefined,
          state: lastProgress,
        });
      }
      if (options?.onProgress && transport.jobs) {
        let lastEmitRev = -1n;
        const emit = () => {
          if (!lastProgress || lastProgress.revision === lastEmitRev) return;
          lastEmitRev = lastProgress.revision;
          options.onProgress!({
            readBytes: total, totalBytes: total, ratio: 1, state: lastProgress,
          });
        };
        const budget = typeof options.progressStepUnits === "number"
          ? Math.max(1, Math.trunc(options.progressStepUnits))
          : 100;
        const started = send({
          case: "jobStart",
          value: create(JobStartRequestSchema, {
            target: {
              case: "importFinish",
              value: create(ImportFinishRequestSchema, { handle }),
            },
            budgetUnits: budget,
          }),
        }, "importFinish");
        runJobLoop(started, options.progressStepUnits, emit, "records");
        emit();
      } else {
        send({
          case: "importFinish",
          value: create(ImportFinishRequestSchema, { handle }),
        }, "importFinish");
      }
      const importMod = importModules.get(adapterId);
      const snapshot = importMod?.progress_snapshot?.();
      if (snapshot && snapshot.length > 0) {
        const snap = fromBinary(ProgressStateSchema, snapshot);
        bridgedProgress = snap;
        observe({ progressState: snap }, adapterId);
      }
      const parts: Uint8Array[] = [];
      while (true) {
        const pulled = send({
          case: "importPull",
          value: create(ImportPullRequestSchema, { handle, maxBytes: 0 }),
        });
        if (pulled.payload.case !== "sessionPull") break;
        const part = pulled.payload.value.output;
        if (!part || part.length === 0) break;
        parts.push(part);
      }
      return concatBytes(parts);
    } finally {
      try {
        transport.process(request({
          case: "importClose",
          value: create(ImportCloseRequestSchema, { handle }),
        }, false));
      } catch { /* 清理失败不覆盖原始错误 */ }
    }
  };

  /** 合并多个 DanmakuBundle，返回字节。 */
  const runMerge = (
    bundles: (DanmakuBundle | Uint8Array)[],
    options: {
      dedupe?: boolean;
      progressStepUnits?: ProgressStepUnits;
      onProgress?: (p: { processed: number; total: number; state?: ProgressState }) => void;
    } | undefined,
  ): Uint8Array => {
    bridgedProgress = undefined;
    const input = bundles.map(bundleBytes);
    const target = create(MergeBundlesRequestSchema, {
      bundles: input,
      dedupe: options?.dedupe ?? false,
    });
    if (!options?.onProgress || input.length <= 1) {
      return bytesOf(send({ case: "mergeBundles", value: target }, "merge"), "merge");
    }
    const budget = resolveBudget(options.progressStepUnits, input.length, "batches");
    let lastRev = -1n;
    const emit = () => {
      if (!lastProgress || lastProgress.revision === lastRev) return;
      lastRev = lastProgress.revision;
      options.onProgress!({
        processed: Number(lastProgress.processed),
        total: Number(lastProgress.total),
        state: lastProgress,
      });
    };
    const started = send({
      case: "jobStart",
      value: create(JobStartRequestSchema, { target: { case: "merge", value: target }, budgetUnits: budget }),
    }, "merge");
    const resp = runJobLoop(started, budget, emit, "batches");
    emit();
    return bytesOf(resp, "merge");
  };

  /** 组件调用（export/plugin）：可分片时用 jobStart(componentCall)。 */
  const runComponentJob = (
    componentId: string,
    payload: Uint8Array,
    importSeed: bigint,
    budgetSpec: ProgressStepUnits | undefined,
    emit: () => void,
    config: Uint8Array = new Uint8Array(0),
  ): Uint8Array => {
    const call = create(ComponentCallRequestSchema, { componentId, payload, importSeed, config });
    const started = send({
      case: "jobStart",
      value: create(JobStartRequestSchema, {
        target: { case: "componentCall", value: call },
        budgetUnits: typeof budgetSpec === "number" ? Math.max(1, Math.trunc(budgetSpec)) : 100,
      }),
    }, componentId);
    const resp = runJobLoop(started, budgetSpec, emit, "records");
    return bytesOf(resp, componentId);
  };

  /** 调用组件（无分片）：直接 componentCall。 */
  const callComponent = (
    componentId: string,
    payload: Uint8Array,
    seed = 0n,
    phase?: string,
    config: Uint8Array = new Uint8Array(0),
  ): Uint8Array => bytesOf(send({
    case: "componentCall",
    value: create(ComponentCallRequestSchema, { componentId, payload, importSeed: seed, config }),
  }, phase), componentId);

  const client: DanAnyClient = {
    abiVersion() {
      return transport.abiVersion();
    },
    process(raw) {
      const bytes = transport.process(raw);
      try {
        observe(fromBinary(ResponseSchema, bytes));
      } catch { /* 非 Response 原始字节由调用方处理 */ }
      return bytes;
    },
    progress() {
      if (bridgedProgress) return bridgedProgress;
      if (!lastProgress) {
        send({ case: "progressQuery", value: create(ProgressQueryRequestSchema, {}) });
      }
      return lastProgress;
    },
    onProgress(cb) {
      progressListeners.add(cb);
      return () => progressListeners.delete(cb);
    },
    async detect(input: BinaryInput, options?: DetectOptionsInit) {
      const { bytes, filename } = await normalizeInput(input);
      const effectiveFilename = options?.filename ?? filename;
      let normalizedBytes = bytes;
      let rawDecompressedBytes: Uint8Array | undefined;
      let detectedEncoding = "";
      let resolvedCodec = options?.codecHint ? (CODEC_MAP[options.codecHint] ?? Codec.NONE) : Codec.NONE;
      let originalSize = bytes.length;
      let normalizedSize = bytes.length;
      suppressMainProgress += 1;
      try {
        const resp = send({
          case: "normalizeInput",
          value: create(NormalizeInputRequestSchema, {
            data: bytes,
            filename: effectiveFilename,
            codecHint: options?.codecHint ? CODEC_MAP[options.codecHint] : undefined,
            decodeTextEncoding: true,
          }),
        }, "normalizeInput", false);
        if (resp.payload.case === "normalizeInput") {
          const p = resp.payload.value;
          normalizedBytes = p.data;
          detectedEncoding = p.detectedEncoding;
          resolvedCodec = p.codec;
          originalSize = Number(p.originalSize);
          normalizedSize = Number(p.normalizedSize);
          rawDecompressedBytes = p.rawData.length > 0 ? p.rawData : p.data;
        }
      } finally {
        suppressMainProgress -= 1;
      }
      const isBinaryAdapter = (id: string, carrier: string): boolean =>
        carrier === "pb" ||
        carrier === "binpb" ||
        carrier === "sqlite" ||
        carrier === "bundle" ||
        id === "dan_any.adapter.bili-pb" ||
        id === "dan_any.adapter.bili-pb-bstar" ||
        id === "dan_any.adapter.bili-pb-command" ||
        id === "dan_any.adapter.iqiyi-pb" ||
        id === "dan_any.adapter.tencent-pb" ||
        id === "dan_any.adapter.xigua-pb" ||
        id === "dan_any.adapter.danuni-v2-pb" ||
        id === "dan_any.adapter.danuni-v3-bundle" ||
        id === "dan_any.adapter.animeko-sqlite";
      const detectBytesFor = (id: string, carrier: string): Uint8Array => {
        if (!isBinaryAdapter(id, carrier)) return normalizedBytes;
        if (!rawDecompressedBytes) {
          suppressMainProgress += 1;
          try {
            const resp = send({
              case: "normalizeInput",
              value: create(NormalizeInputRequestSchema, {
                data: bytes,
                filename: effectiveFilename,
                codecHint: options?.codecHint ? CODEC_MAP[options.codecHint] : undefined,
                decodeTextEncoding: false,
              }),
            }, "normalizeInput", false);
            rawDecompressedBytes = resp.payload.case === "normalizeInput"
              ? resp.payload.value.data
              : bytes;
          } finally {
            suppressMainProgress -= 1;
          }
        }
        return rawDecompressedBytes;
      };
      const compressed = resolvedCodec === Codec.GZIP ||
        resolvedCodec === Codec.ZLIB ||
        resolvedCodec === Codec.DEFLATE ||
        resolvedCodec === Codec.BROTLI;
      const rawRegs = effectiveAdapters(options?.adapters);
      let regs = rawRegs.map(buildRegistration);
      const sourceText = `${filename ?? ""} ${options?.filename ?? ""} ${options?.url ?? ""} ${options?.contentType ?? ""}`.toLowerCase();
      if (sourceText.trim() !== "") {
        const pathCandidates = [filename, options?.filename, options?.url]
          .filter((v): v is string => !!v)
          .map((v) => {
            const clean = v.toLowerCase().split(/[?#]/, 1)[0] ?? "";
            return compressed ? clean.replace(/\.(gz|zz|z|br)$/, "") : clean;
          });
        const contentTypeText = (options?.contentType ?? "").toLowerCase();
        const primaryMime = contentTypeText.split(";", 1)[0]?.trim() ?? "";
        const hintScore = (reg: AdapterRegistrationInit): number => {
          const id = canonicalAdapterId(reg.id).toLowerCase();
          const slug = id.startsWith(ADAPTER_PREFIX) ? id.slice(ADAPTER_PREFIX.length) : id;
          const platform = (reg.platform ?? "").toLowerCase();
          const carrier = (reg.carrier ?? "").toLowerCase();
          let value = 0;
          if (slug && sourceText.includes(slug)) value = 8;
          else if (sourceText.includes(id)) value = 7;
          else if (platform && sourceText.includes(platform)) value = 4;
          if (carrier && (
            sourceText.includes(`.${carrier}`) ||
            sourceText.includes(`/${carrier}`) ||
            sourceText.includes(`;${carrier}`)
          )) value += 2;
          const exts = reg.extensions ?? [];
          if (
            exts.length > 0 &&
            pathCandidates.some((p) => exts.some((ext) => {
              const e = ext.toLowerCase();
              return e.length > 0 && p.endsWith(e);
            }))
          ) value += 3;
          const mimes = reg.mimes ?? [];
          if (
            primaryMime &&
            mimes.some((m) => {
              const lower = m.toLowerCase();
              return lower === primaryMime || contentTypeText.includes(lower);
            })
          ) value += 2;
          return value;
        };
        regs = rawRegs
          .map((raw, index) => ({ reg: buildRegistration(raw), index, value: hintScore(raw) }))
          .sort((a, b) => b.value - a.value || a.index - b.index)
          .map((entry) => entry.reg);
      }
      const total = regs.length;
      const candidates: DetectResult["candidates"] = [];
      let detectRevision = 0n;
      const publish = (args: { processed: number; total: number; componentId: string; phase: number }) => {
        detectRevision += 1n;
        const state = create(ProgressStateSchema, {
          operation: ProgressOperation.DETECT,
          phase: args.phase,
          phasePlan: [ProgressPhase.DETECT],
          phaseIndex: 0,
          unit: ProgressUnit.STEPS,
          processed: BigInt(args.processed),
          total: BigInt(args.total),
          componentId: args.componentId,
          message: args.componentId,
          revision: detectRevision,
        });
        lastProgress = state;
        for (const listener of progressListeners) listener(state);
        options?.onProgress?.({ processed: args.processed, total: args.total, state });
      };
      const trialImportHit = (regId: string, carrier: string): boolean => {
        const stream = client.createStream(regId, {
          filename: effectiveFilename,
          codec: "none",
          adapters: options?.adapters,
        });
        try {
          stream.push(detectBytesFor(regId, carrier));
          const count = stream.finish();
          return count > 0;
        } catch {
          return false;
        } finally {
          stream.close();
        }
      };
      let tested = 0;
      suppressMainProgress += 1;
      try {
        for (let i = 0; i < regs.length; i++) {
          const reg = regs[i]!;
          publish({ processed: i, total, componentId: reg.id, phase: ProgressPhase.DETECT });
          const detectId = reg.detectComponentId;
          let hit = false;
          let usedFallback = false;
          if (reg.canDetect && detectId.length > 0) {
            try {
              const result = callComponent(detectId, detectBytesFor(reg.id, reg.carrier), 0n, "detect");
              hit = result.length > 0 && result[0] === 1;
            } catch {
              usedFallback = true;
            }
          } else {
            usedFallback = true;
          }
          if (usedFallback) hit = trialImportHit(reg.id, reg.carrier);
          if (hit) {
            candidates.push({
              adapterId: reg.id,
              format: reg.carrier || "unknown",
              platform: reg.platform || "unknown",
              confidence: 1,
              codec: resolvedCodec,
              evidence: usedFallback ? "stream import fallback" : "detect component",
            } as DetectResult["candidates"][number]);
            tested = i + 1;
            publish({ processed: tested, total, componentId: reg.id, phase: ProgressPhase.DONE });
            break;
          }
          tested = i + 1;
          publish({ processed: tested, total, componentId: reg.id, phase: ProgressPhase.DETECT });
        }
        if (candidates.length === 0) {
          publish({ processed: tested, total, componentId: "", phase: ProgressPhase.DONE });
        }
      } finally {
        suppressMainProgress -= 1;
      }
      return {
        candidates,
        codec: resolvedCodec,
        originalSize,
        normalizedSize,
        error: undefined,
      } as DetectResult;
    },
    async import(input, adapterId, options) {
      return fromBinary(DanmakuBundleSchema, await runImportSession(input, adapterId, options));
    },
    async importBytes(input, adapterId, options) {
      return runImportSession(input, adapterId, options);
    },
    importRecordsBytes(records, options) {
      const fillDigests = (bytes: Uint8Array): Uint8Array => {
        if (transport.fillBundleDigests) {
          return transport.fillBundleDigests(bytes);
        }
        const resp = send(
          {
            case: "componentCall",
            value: create(ComponentCallRequestSchema, {
              componentId: "dan_any.core.digest.fill_bundle_digests",
              payload: bytes,
            }),
          },
          "importRecords",
        );
        return bytesOf(resp, "importRecords");
      };
      return buildBundleBytesFromRecords(records, fillDigests, options);
    },
    importRecords(records, options) {
      const fillDigests = (bytes: Uint8Array): Uint8Array => {
        if (transport.fillBundleDigests) {
          return transport.fillBundleDigests(bytes);
        }
        const resp = send(
          {
            case: "componentCall",
            value: create(ComponentCallRequestSchema, {
              componentId: "dan_any.core.digest.fill_bundle_digests",
              payload: bytes,
            }),
          },
          "importRecords",
        );
        return bytesOf(resp, "importRecords");
      };
      return buildBundleFromRecords(records, fillDigests, options);
    },
    batchSummary(bundle, options) {
      const sections = (options?.include ?? []).map((s) =>
        s === "position" ? SummarySection.POSITION
        : s === "advanced" ? SummarySection.ADVANCED
        : SummarySection.AUTHORS,
      );
      const resp = send({
        case: "batchSummary",
        value: create(BatchSummaryRequestSchema, { bundle: bundleBytes(bundle), include: sections }),
      }, "batchSummary");
      if (resp.payload.case !== "batchSummary") {
        throw new DanAnyError("dan-any: batchSummary 未返回摘要", "INVALID_INPUT", { phase: "batchSummary" });
      }
      const s = resp.payload.value;
      return {
        bytes: Number(s.totalBytes),
        records: s.records,
        origins: s.origins,
        links: s.originLinks,
        attachments: s.attachments,
        weightSignals: s.weightSignals,
        relations: s.relations,
        mergeGroups: s.mergeGroups,
        hasPreservation: s.hasPreservation,
        hasDedupeReport: s.hasDedupeReport,
        minPositionMs: s.minPositionMs,
        maxPositionMs: s.maxPositionMs,
        recordsWithoutPosition: s.recordsWithoutPosition,
        advancedRecords: s.advancedRecords,
        recordsWithAuthor: s.recordsWithAuthor,
        distinctAuthors: s.distinctAuthors,
      };
    },
    projectBatch(bundle, projection) {
      const resp = send({
        case: "batchProject",
        value: create(BatchProjectRequestSchema, {
          bundle: bundleBytes(bundle),
          projection: create(BatchProjectionSchema, {
            topLevelFields: projection.topLevelFields ?? [],
            recordFields: projection.recordFields ?? [],
            originFields: projection.originFields ?? [],
            linkFields: projection.linkFields ?? [],
          }),
        }),
      }, "batchProject");
      return bytesOf(resp, "batchProject");
    },
    splitBatch(bundle, options) {
      const resp = send({
        case: "splitBatch",
        value: create(SplitBatchRequestSchema, {
          bundle: bundleBytes(bundle),
          config: create(SplitBatchConfigSchema, {
            recordsPerChunk: options.recordsPerChunk,
            mode: options.mode === "fullMetadata" ? SplitMode.FULL_METADATA : SplitMode.RECORDS_ONLY,
          }),
        }),
      }, "splitBatch");
      if (resp.payload.case !== "splitBatch") {
        throw new DanAnyError("dan-any: splitBatch 未返回分片", "INVALID_INPUT", { phase: "splitBatch" });
      }
      return resp.payload.value.chunks;
    },
    merge(bundles, options) {
      return fromBinary(DanmakuBundleSchema, runMerge(bundles, options));
    },
    mergeBytes(bundles, options) {
      return runMerge(bundles, options);
    },
    export(bundle, adapterId, adapters, options) {
      bridgedProgress = undefined;
      const key = exportComponentKey(adapterId);
      const reg = effectiveAdapters(adapters).find((r) =>
        canonicalAdapterId(r.id) === canonicalAdapterId(adapterId) ||
        r.exportComponentId === adapterId ||
        r.exportComponentId === key,
      );
      const cid = reg?.exportComponentId || key;
      const mod = exportModules.get(cid) ?? exportModules.get(key);
      const body = bundleBytes(bundle);
      const config = options?.config ?? new Uint8Array(0);
      let lastEmitRev = -1n;
      const emit = () => {
        if (!lastProgress || lastProgress.revision === lastEmitRev) return;
        lastEmitRev = lastProgress.revision;
        options?.onProgress?.({
          processed: Number(lastProgress.processed),
          total: Number(lastProgress.total),
          state: lastProgress,
        });
      };
      let result: Uint8Array;
      const checkedCid = `${cid}:checked`;
      const callCheckedExport = (): Uint8Array => {
        try {
          return unpackExportFrame(callComponent(checkedCid, body, 0n, "export", config), cid);
        } catch (error) {
          if (isUnknownComponentError(error)) {
            return callComponent(cid, body, 0n, "export", config);
          }
          throw error;
        }
      };
      if (options?.onProgress && transport.jobs) {
        result = runComponentJob(cid, body, 0n, options.progressStepUnits, emit, config);
      } else if (options?.onProgress && mod?.component_export_job && mod.component_export_step) {
        const head = mod.component_export_job(body, config);
        const total = head.length === 4
          ? new DataView(head.buffer, head.byteOffset, 4).getUint32(0, false)
          : 0;
        if (total > 0) {
          const budget = resolveBudget(options.progressStepUnits, total, "records");
          let step = mod.component_export_step(budget);
          while (step.length > 0 && step[0] === 0) {
            emit();
            step = mod.component_export_step(budget);
          }
          if (step.length === 0 || step[0] !== 1) {
            mod.component_export_abort?.();
            throw new DanAnyError(`dan-any: 导出分片失败: ${cid}`, AbiStatus.CONVERT_ERROR, {
              phase: "export",
              details: { componentId: cid },
            });
          }
          result = step.subarray(1);
        } else {
          result = callCheckedExport();
        }
      } else {
        result = callCheckedExport();
      }
      // 单次 componentCall 不带进度快照：补一个 EXPORT/DONE 视图，让 convert 能区分两阶段。
      if (options?.onProgress && !transport.jobs) {
        const records = bundle instanceof Uint8Array
          ? (() => { try { return fromBinary(DanmakuBundleSchema, bundle).records.length; } catch { return 0; } })()
          : bundle.records.length;
        const state = create(ProgressStateSchema, {
          operation: ProgressOperation.EXPORT,
          phase: ProgressPhase.DONE,
          phasePlan: [ProgressPhase.SERIALIZE, ProgressPhase.DONE],
          phaseIndex: 1,
          unit: ProgressUnit.RECORDS,
          processed: BigInt(records),
          total: BigInt(records),
          componentId: cid.startsWith(ADAPTER_PREFIX)
            ? TRANSFORMER_PREFIX + cid.slice(ADAPTER_PREFIX.length).replace(/:export$/, "")
            : cid.replace(/:export$/, ""),
          revision: (lastProgress?.revision ?? 0n) + 1n,
        });
        lastProgress = state;
        for (const listener of progressListeners) listener(state);
      }
      emit();
      return result;
    },
    async convert(input: BinaryInput, options: ConvertOptionsInit) {
      const adapters = effectiveAdapters(options.adapters);
      const toId = canonicalAdapterId(options.to);
      let inputAdapterId: string;
      const from = options.from ?? "auto";
      if (from === "auto") {
        const detected = await client.detect(input, { ...options.detectOptions, adapters });
        const first = detected.candidates[0];
        if (!first) {
          throw new DanAnyError("dan-any: convert 自动检测未找到适配器", AbiStatus.CONVERT_ERROR, {
            phase: "detect",
          });
        }
        inputAdapterId = canonicalAdapterId(first.adapterId);
      } else if (typeof from === "object" && "platform" in from) {
        const detected = await client.detect(input, {
          ...options.detectOptions,
          platformHint: from.platform,
          adapters,
        });
        const first = detected.candidates[0];
        if (!first) {
          throw new DanAnyError(
            `dan-any: convert 平台 ${from.platform} 未匹配适配器`,
            AbiStatus.CONVERT_ERROR,
            { phase: "detect" },
          );
        }
        inputAdapterId = canonicalAdapterId(first.adapterId);
      } else if (typeof from === "object" && "group" in from) {
        let chosen: string | undefined;
        for (const id of from.group) {
          const detected = await client.detect(input, {
            ...options.detectOptions,
            adapterId: canonicalAdapterId(id),
            adapters,
          });
          if (detected.candidates.length > 0) {
            chosen = canonicalAdapterId(detected.candidates[0].adapterId);
            break;
          }
        }
        if (!chosen) {
          throw new DanAnyError("dan-any: convert 组内无适配器匹配", AbiStatus.CONVERT_ERROR, {
            phase: "detect",
          });
        }
        inputAdapterId = chosen;
      } else {
        const id = typeof from === "string" ? from : from.adapter;
        inputAdapterId = canonicalAdapterId(id);
      }
      const imported = await client.import(input, inputAdapterId, {
        adapters,
        codecHint: options.detectOptions?.codecHint,
        filename: options.detectOptions?.filename,
        totalBytes: options.totalBytes,
        createdAtMs: options.createdAtMs,
        seed: options.seed,
        onProgress: options.onProgress,
        chunkSize: undefined,
        attachment: undefined,
        dedupe: undefined,
        jobIndex: undefined,
        url: options.detectOptions?.url,
        contentType: options.detectOptions?.contentType,
        contentEncoding: options.detectOptions?.contentEncoding,
        platformHint: options.detectOptions?.platformHint,
        config: options.importConfig,
      } as ImportOptionsInit);
      const bytes = client.export(imported, toId, adapters, {
        onProgress: options.onProgress
          ? (p) => options.onProgress!({
              readBytes: p.processed,
              totalBytes: p.total,
              ratio: p.total > 0 ? p.processed / p.total : undefined,
              state: p.state,
            })
          : undefined,
        progressStepUnits: options.progressStepUnits,
        config: options.exportConfig,
      });
      return {
        bundle: imported,
        bytes,
        inputAdapterId,
        inputFormat: adapters.find((r) => canonicalAdapterId(r.id) === inputAdapterId)?.carrier ?? "unknown",
        outputAdapterId: toId,
        outputFormat: adapters.find((r) => {
          const canonical = canonicalAdapterId(r.id);
          return canonical === toId || exportComponentKey(canonical) === exportComponentKey(toId);
        })?.carrier ?? "unknown",
      };
    },
    validate(bundle) {
      const resp = send({
        case: "validate",
        value: create(ValidateRequestSchema, { bundle: bundleBytes(bundle) }),
      }, "validate");
      if (resp.payload.case !== "validate") {
        throw new DanAnyError("dan-any: validate 未返回校验结果", "INVALID_INPUT", { phase: "validate" });
      }
      return resp.payload.value.errors;
    },
    plugin(pluginId, method, config, bundle, options) {
      bridgedProgress = undefined;
      const payload = create(PluginRequestSchema, {
        pluginId,
        method,
        payload: pluginPayloadBytes(bundle, "bundle"),
        config: pluginPayloadBytes(config, "config"),
        createdAtMs: options?.createdAtMs ?? 0n,
        envEntries: envSnapshot.map(encodeEnvEntry),
      });
      const pluginRequest = toBinary(PluginRequestSchema, payload);
      let lastEmitRev = -1n;
      const emit = () => {
        if (!lastProgress || lastProgress.revision === lastEmitRev) return;
        lastEmitRev = lastProgress.revision;
        const total = lastProgress.total;
        options?.onProgress?.({
          processed: Number(lastProgress.processed),
          total: Number(total),
          ratio: total > 0n ? Number(lastProgress.processed) / Number(total) : undefined,
          state: lastProgress,
        });
      };
      const decodePlugin = (bytes: Uint8Array): PluginResponse => {
        const resp = fromBinary(PluginResponseSchema, bytes) as PluginResponse;
        if (resp.status !== PluginStatus.OK) {
          throw new DanAnyError(
            `dan-any 插件 ${pluginId}.${method} 错误 ${resp.status}: ${resp.error || "unknown"}`,
            resp.status,
            { phase: "plugin", details: { pluginId, method, error: resp.error } },
          );
        }
        return resp;
      };
      if (options?.onProgress && transport.jobs) {
        const resp = decodePlugin(runComponentJob(pluginId, pluginRequest, 0n, options.progressStepUnits, emit));
        emit();
        return resp;
      }
      const mod = pluginModules.get(pluginId);
      if (options?.onProgress && mod?.component_call_job && mod.component_call_step) {
        const head = mod.component_call_job(pluginRequest);
        const total = head.length === 4
          ? new DataView(head.buffer, head.byteOffset, 4).getUint32(0, false)
          : 0;
        if (total > 0) {
          const budget = resolveBudget(options.progressStepUnits, total, "records");
          let step = mod.component_call_step(budget);
          while (step.length > 0 && step[0] === 0) {
            emit();
            step = mod.component_call_step(budget);
          }
          if (step.length === 0 || step[0] !== 1) {
            mod.component_call_abort?.();
            throw new DanAnyError(`dan-any: 插件分片失败: ${pluginId}.${method}`, "INVALID_INPUT", { phase: "plugin" });
          }
          return decodePlugin(step.subarray(1));
        }
      }
      const result = decodePlugin(
        mod?.component_call_with_lookup
          ? mod.component_call_with_lookup(pluginRequest, downgradeHandlers)
          : mod?.component_call_with_profiles
            ? mod.component_call_with_profiles(pluginRequest, weightFormulaProfiles)
            : callComponent(pluginId, pluginRequest, 0n, "plugin"),
      );
      if (options?.onProgress && !transport.jobs) {
        let records = 1n;
        try {
          records = BigInt(fromBinary(DanmakuBundleSchema, bundle).records.length);
        } catch { /* 插件专有输入不是 DanmakuBundle */ }
        const state = create(ProgressStateSchema, {
          operation: ProgressOperation.PLUGIN,
          phase: ProgressPhase.DONE,
          phasePlan: [ProgressPhase.PROCESS, ProgressPhase.DONE],
          phaseIndex: 1,
          unit: ProgressUnit.RECORDS,
          processed: records,
          total: records,
          pluginId,
          method,
          revision: (lastProgress?.revision ?? 0n) + 1n,
        });
        lastProgress = state;
        for (const listener of progressListeners) listener(state);
        emit();
      }
      return result;
    },
    runPipeline(bundle, steps, options) {
      const digestMode =
        options?.digestMode === "skip_for_view"
          ? PipelineDigestMode.PIPELINE_DIGEST_SKIP_FOR_VIEW
          : options?.digestMode === "every_step"
            ? PipelineDigestMode.PIPELINE_DIGEST_EVERY_STEP
            : PipelineDigestMode.PIPELINE_DIGEST_ONCE_AT_END;
      const resp = send(
        {
          case: "runPipeline",
          value: create(RunPipelineRequestSchema, {
            bundle: bundleBytes(bundle),
            steps: steps.map((step) =>
              create(PluginPipelineStepSchema, {
                pluginId: step.pluginId,
                method: step.method,
                config: step.config ?? new Uint8Array(0),
              }),
            ),
            digestMode,
            ...(options?.createdAtMs !== undefined ? { createdAtMs: options.createdAtMs } : {}),
          }),
        },
        "plugin",
      );
      if (resp.payload.case !== "runPipeline") {
        throw new DanAnyError("dan-any: runPipeline 未返回管线结果", "INVALID_INPUT", { phase: "plugin" });
      }
      return {
        bundle: resp.payload.value.bundle,
        stepReports: resp.payload.value.stepReports.map((r) => ({
          pluginId: r.pluginId,
          method: r.method,
          report: r.report,
        })),
      };
    },
    createStream(adapterId: string, options?: StreamOptionsInit): DanAnyStream {
      const adapter = canonicalAdapterId(adapterId);
      const config = create(StreamImportConfigSchema, {
        adapterId: adapter,
        sourceFilename: options?.filename,
        codec: options?.codec ? CODEC_MAP[options.codec] : undefined,
        jobIndex: options?.jobIndex ?? 0,
        totalBytes: BigInt(Math.trunc(options?.totalBytes ?? 0)),
        processorPluginId: options?.processor?.pluginId ?? "",
        processorMethod: options?.processor?.method ?? "",
        processorConfig: options?.processor?.config ?? new Uint8Array(0),
        disableStreamDedupe: options?.disableStreamDedupe ?? false,
        disableRecordStream: options?.disableRecordStream ?? false,
        chunkSize: options?.chunkSize ?? 0,
        seenStrict: options?.seenStrict ?? [],
        seenContent: options?.seenContent ?? [],
        createdAtMs: options?.createdAtMs ?? 0n,
        importSeed: options?.seed ?? 0n,
      });
      const opened = send({
        case: "streamOpen",
        value: create(StreamOpenRequestSchema, { config }),
      }, "streamOpen");
      if (opened.payload.case !== "sessionOpen") {
        throw new DanAnyError("dan-any: streamOpen 未返回 sessionOpen", "INVALID_INPUT", { phase: "streamOpen" });
      }
      const handle = opened.payload.value.handle;
      let localRead = 0;
      let closed = false;
      const call = (
        payload: Parameters<typeof create<typeof RequestSchema>>[1]["payload"],
      ): ResponseMessage => statusOf(transport.process(request(payload)), observe);
      if (options?.byteStore) {
        const store = options.byteStore;
        const storeId = `dan-any:store:${handle}`;
        transport.registerComponent(storeId, (raw) => {
          if (raw.length === 1 && raw[0] === 0) {
            const out = new Uint8Array(8);
            new DataView(out.buffer).setBigUint64(0, BigInt(store.byteLength()), false);
            return out;
          }
          if (raw.length === 13 && raw[0] === 1) {
            const view = new DataView(raw.buffer, raw.byteOffset, raw.byteLength);
            return store.readRange(Number(view.getBigUint64(1, false)), view.getUint32(9, false));
          }
          return new Uint8Array(0);
        });
        call({
          case: "streamSetStore",
          value: create(StreamSetStoreRequestSchema, { storeComponentId: storeId }),
        });
      }
      return {
        handle,
        push(chunk: Uint8Array) {
          if (closed) throw new DanAnyError("dan-any stream 已关闭", "INVALID_INPUT");
          if (options?.byteStore) {
            options.byteStore.push(chunk);
            localRead += chunk.length;
          } else {
            const resp = call({
              case: "streamPush",
              value: create(StreamPushRequestSchema, { handle, chunk }),
            });
            localRead = resp.payload.case === "sessionPush"
              ? Number(resp.payload.value.progressRead)
              : localRead + chunk.length;
          }
          const total = options?.totalBytes ?? 0;
          options?.onProgress?.({
            readBytes: localRead,
            totalBytes: total,
            ratio: total > 0 ? localRead / total : undefined,
            state: lastProgress,
          });
        },
        finish(): number {
          if (closed) throw new DanAnyError("dan-any stream 已关闭", "INVALID_INPUT");
          const resp = call({ case: "streamFinish", value: create(StreamFinishRequestSchema, { handle }) });
          return resp.payload.case === "sessionFinish" ? resp.payload.value.recordCount : 0;
        },
        pull(maxBytes = 0): Uint8Array {
          if (closed) throw new DanAnyError("dan-any stream 已关闭", "INVALID_INPUT");
          const chunks: Uint8Array[] = [];
          if (maxBytes > 0) {
            const resp = call({ case: "streamPull", value: create(StreamPullRequestSchema, { handle, maxBytes }) });
            return resp.payload.case === "sessionPull" ? resp.payload.value.output : new Uint8Array(0);
          }
          while (true) {
            const resp = call({ case: "streamPull", value: create(StreamPullRequestSchema, { handle, maxBytes: 0 }) });
            const part = resp.payload.case === "sessionPull" ? resp.payload.value.output : new Uint8Array(0);
            if (!part || part.length === 0) break;
            chunks.push(part);
          }
          return concatBytes(chunks);
        },
        close() {
          if (closed) return;
          closed = true;
          options?.byteStore?.close?.();
          try {
            call({ case: "streamClose", value: create(StreamCloseRequestSchema, { handle }) });
          } catch { /* 清理失败不覆盖原始错误 */ }
        },
      };
    },
    use(modules: UseModule) {
      const list = Array.isArray(modules) ? modules : [modules];
      for (const entry of list) {
        if ("id" in entry && "component" in entry) {
          const component = entry.component;
          const id = entry.id;
          if (component.component_call || id.startsWith("dan_any.plugin.")) {
            client.registerPlugin(id, component);
          } else {
            client.registerAdapter(id, component);
          }
        } else {
          const component = entry as ComponentModule;
          if (
            (component.component_downgrades || component.component_weight_formulas) &&
            !component.component_info &&
            !component.component_call
          ) {
            if (component.component_downgrades) {
              for (const [platform, handler] of Object.entries(component.component_downgrades)) {
                addDowngradeHandler(platform, handler);
              }
            }
            if (component.component_weight_formulas) {
              for (const [platform, profile] of Object.entries(component.component_weight_formulas)) {
                addWeightFormulaProfile(platform, profile);
              }
            }
            continue;
          }
          const first = component.component_info
            ? (() => { try { return new TextDecoder().decode(component.component_info!()).split("|")[0] ?? ""; } catch { return ""; } })()
            : "";
          if (first.startsWith("dan_any.plugin.") || component.component_call) {
            client.registerPlugin(first || `dan_any.plugin.${component.component_call ? "anonymous" : "unknown"}`, component);
          } else if (first.startsWith(ADAPTER_PREFIX)) {
            client.registerAdapter(first, component);
          } else {
            throw new DanAnyError(
              "dan-any: use() 无法从模块推导 id；请用 { id, component } 形式",
              "INVALID_INPUT",
            );
          }
        }
      }
      return this;
    },
    registerAdapter(idOrModule: string | ComponentModule, component?: ComponentModule) {
      if (typeof idOrModule !== "string") {
        const reg = registrationFromModule("", idOrModule);
        registeredAdapters.set(reg.id, reg);
        client.registerComponentModule(reg.id, idOrModule);
        return reg;
      }
      if (!component) {
        throw new DanAnyError("dan-any: registerAdapter 需要 component", "INVALID_INPUT");
      }
      const reg = registrationFromModule(idOrModule, component);
      registeredAdapters.set(reg.id, reg);
      client.registerComponentModule(reg.id, component);
      return reg;
    },
    registerPlugin(idOrModule: string | ComponentModule, component?: ComponentModule) {
      if (typeof idOrModule !== "string") {
        const id = pluginIdFromModule("", idOrModule);
        client.registerPluginModule(id, idOrModule);
        return;
      }
      if (!component) {
        throw new DanAnyError("dan-any: registerPlugin 需要 component", "INVALID_INPUT");
      }
      client.registerPluginModule(pluginIdFromModule(idOrModule, component), component);
    },
    registerAdapterComponent(id, handler) {
      transport.registerComponent(id, handler);
    },
    registerComponentModule(id, component) {
      const reg = registrationFromModule(id, component);
      const canonical = reg.id;
      registeredAdapters.set(canonical, reg);
      if (component.component_import) {
        importModules.set(canonical, component);
        transport.registerComponent(reg.componentId!, (payload: Uint8Array, seed: bigint, config?: Uint8Array) =>
          component.component_import!(payload, seed, config));
      }
      if (component.component_detect) {
        transport.registerComponent(reg.detectComponentId!, (payload: Uint8Array) =>
          new Uint8Array([component.component_detect!(payload) ? 1 : 0]));
      }
      if (component.component_export) {
        exportModules.set(reg.exportComponentId!, component);
        transport.registerComponent(reg.exportComponentId!, (payload: Uint8Array, _seed: bigint, config?: Uint8Array) =>
          component.component_export!(payload, config));
        transport.registerComponent(`${reg.exportComponentId!}:checked`, (payload: Uint8Array, _seed: bigint, config?: Uint8Array) => {
          try {
            const out = component.component_export!(payload, config);
            if (!(out instanceof Uint8Array)) return frameExportError("export returned no bytes");
            return frameExportOk(out);
          } catch (error) {
            return frameExportError(error instanceof Error ? error.message : String(error));
          }
        });
      }
      if (component.component_downgrade) {
        const platform = component.component_downgrade_platform
          ? new TextDecoder().decode(component.component_downgrade_platform())
          : reg.platform;
        addDowngradeHandler(platform, component.component_downgrade);
      }
      if (component.component_downgrades) {
        for (const [platform, handler] of Object.entries(component.component_downgrades)) {
          addDowngradeHandler(platform, handler);
        }
      }
      if (component.component_weight_formula) {
        const platform = component.component_weight_formula_platform
          ? new TextDecoder().decode(component.component_weight_formula_platform())
          : reg.platform;
        addWeightFormulaProfile(platform, component.component_weight_formula);
      }
      if (component.component_weight_formulas) {
        for (const [platform, profile] of Object.entries(component.component_weight_formulas)) {
          addWeightFormulaProfile(platform, profile);
        }
      }
      return reg;
    },
    registerPluginModule(id, module) {
      const pluginId = pluginIdFromModule(id, module);
      pluginModules.set(pluginId, module);
      if (!module.component_call) {
        throw new DanAnyError(`dan-any: 插件模块 ${id} 缺少 component_call`, "INVALID_INPUT");
      }
      if (module.component_call_with_lookup) {
        transport.registerComponent(pluginId, (payload: Uint8Array) =>
          module.component_call_with_lookup!(payload, downgradeHandlers));
      } else if (module.component_call_with_profiles) {
        transport.registerComponent(pluginId, (payload: Uint8Array) =>
          module.component_call_with_profiles!(payload, weightFormulaProfiles));
      } else {
        transport.registerComponent(pluginId, (payload: Uint8Array) => module.component_call!(payload));
      }
    },
    setEnv(entries) {
      envSnapshot = [...entries];
      const payload: Parameters<typeof create<typeof RequestSchema>>[1]["payload"] = {
        case: "envSet",
        value: create(EnvSetRequestSchema, { entries: entries.map(encodeEnvEntry) }),
      };
      for (const t of transportList) {
        statusOf(t.process(request(payload)), observe, "envSet");
      }
    },
  };

  for (const reg of options?.builtinAdapters ?? []) {
    registeredAdapters.set(canonicalAdapterId(reg.id), {
      ...reg,
      id: canonicalAdapterId(reg.id),
      componentId: reg.componentId ?? canonicalAdapterId(reg.id),
      detectComponentId: reg.detectComponentId ?? `${canonicalAdapterId(reg.id)}:detect`,
      exportComponentId: reg.exportComponentId ?? exportComponentKey(reg.id),
    });
  }
  const initialEnv = [
    ...(options?.autoEnv === false ? [] : collectAutoEnv()),
    ...(options?.env ?? []),
  ];
  if (initialEnv.length > 0) client.setEnv(initialEnv);
  return client;
}

/** 拼接 PULL 片段。 */
function concatBytes(chunks: Uint8Array[]): Uint8Array {
  if (chunks.length === 1) return chunks[0]!;
  const total = chunks.reduce((n, c) => n + c.length, 0);
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    out.set(c, off);
    off += c.length;
  }
  return out;
}

export { createDanAnyClient as createClient };
