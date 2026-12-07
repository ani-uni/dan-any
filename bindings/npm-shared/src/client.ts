// DanAnyClient：JS 与 WASM 共用。唯一差异是注入的 Transport（初始化时决定）。

import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  RequestSchema,
  ResponseSchema,
  Op,
  InputSelectionSchema,
  AdapterRegistrationSchema,
  EnvEntrySchema,
  ImportConfigSchema,
  ImportOutput,
  ImportAttachment,
  BatchProjectionSchema,
} from "./gen/dan_any/abi/v1/abi_pb.js";
import {
  DetectOptionsSchema,
  DetectResultSchema,
  SourceHintSchema,
  Codec,
} from "./gen/dan_any/parser/v1/parser_pb.js";
import {
  ImportBatchSchema,
  type ImportBatch,
} from "./gen/dan_any/v3/bundle_pb.js";
import {
  ProgressOperation,
  ProgressPhase,
  ProgressUnit,
  ProgressStateSchema,
} from "./gen/dan_any/abi/v1/progress_pb.js";
import type { ProgressState } from "./gen/dan_any/abi/v1/progress_pb.js";
import {
  PluginRequestSchema,
  PluginResponseSchema,
  PluginStatus,
  type PluginResponse,
} from "./gen/dan_any/v3/plugin_pb.js";
import type {
  DetectResult,
  ConvertResult,
} from "./types.js";
import type {
  AdapterRegistrationInit,
  AdapterSelection,
  BinaryInput,
  ComponentHandler,
  ConvertOptionsInit,
  DanAnyClient,
  DetectOptionsInit,
  ImportOptionsInit,
  StreamOptionsInit,
  DanAnyStream,
  ComponentModule,
  EnvEntryInit,
  EnvOptionsInit,
  ProgressStepUnits,
} from "./types.js";
import { normalizeInput } from "./io.js";

/** 传输层：JS 直接调用 MoonBit JS 产物；WASM 走 loader + 标量 ABI。 */
export interface Transport {
  abiVersion(): number;
  process(request: Uint8Array): Uint8Array;
  registerComponent(id: string, handler: ComponentHandler): void;
  /** 是否支持 ABI 作业协议（WASM 宿主：OP_COMPONENT_CALL + job_budget_units）。 */
  jobs?: boolean;
}

const CODEC_MAP: Record<string, Codec> = {
  unknown: Codec.UNKNOWN,
  none: Codec.NONE,
  gzip: Codec.GZIP,
  zlib: Codec.ZLIB,
  deflate: Codec.DEFLATE,
  brotli: Codec.BROTLI,
};

function statusOf(response: Uint8Array, observe?: (resp: ReturnType<typeof fromBinary<typeof ResponseSchema>>) => void) {
  const resp = fromBinary(ResponseSchema, response);
  observe?.(resp);
  if (resp.status < 0) {
    throw new Error(`dan-any ABI 错误 ${resp.status}: ${resp.error ?? ""}`);
  }
  return resp;
}

/** ABI 组件帧：u32_be(id_len) + id + u64_be(seed) + payload（seed 仅导入使用，其余为 0）。 */
function frameOf(componentId: string, payload: Uint8Array, seed: bigint = 0n): Uint8Array {
  const idBytes = new TextEncoder().encode(componentId);
  const frame = new Uint8Array(4 + idBytes.length + 8 + payload.length);
  const view = new DataView(frame.buffer);
  view.setUint32(0, idBytes.length, false);
  frame.set(idBytes, 4);
  view.setBigUint64(4 + idBytes.length, seed, false);
  frame.set(payload, 4 + idBytes.length + 8);
  return frame;
}

function batchBytes(batch: ImportBatch | Uint8Array): Uint8Array {
  return batch instanceof Uint8Array ? batch : toBinary(ImportBatchSchema, batch);
}

/** 插件 config/batch：必须是按插件 schema 编码的 protobuf 二进制；拒绝普通对象。 */
function pluginPayloadBytes(value: unknown, label: string): Uint8Array {
  if (!(value instanceof Uint8Array)) {
    throw new TypeError(`dan-any 插件 ${label} 必须是 Uint8Array（按插件 proto 用 toBinary 编码）`);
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

function buildSelection(from: AdapterSelection | undefined) {
  if (from === undefined || from === "auto") {
    return create(InputSelectionSchema, { kind: { case: "auto", value: true } });
  }
  if (typeof from === "string") {
    return create(InputSelectionSchema, { kind: { case: "explicitAdapterId", value: from } });
  }
  if ("platform" in from) {
    return create(InputSelectionSchema, { kind: { case: "platform", value: from.platform } });
  }
  if ("adapter" in from) {
    return create(InputSelectionSchema, { kind: { case: "explicitAdapterId", value: from.adapter } });
  }
  if ("group" in from) {
    return create(InputSelectionSchema, {
      kind: {
        case: "group",
        value: { adapterIds: from.group },
      },
    });
  }
  throw new TypeError("dan-any: 无法识别的 adapter 选择");
}

function buildRegistration(r: AdapterRegistrationInit) {
  return create(AdapterRegistrationSchema, {
    id: r.id,
    componentId: r.componentId ?? r.id,
    version: r.version ?? "",
    platform: r.platform,
    carrier: r.carrier,
    formatVersion: r.formatVersion,
    source: r.source,
    canDetect: r.canDetect ?? false,
    canImport: r.canImport ?? false,
    canExport: r.canExport ?? false,
    detectComponentId: r.detectComponentId ?? "",
    exportComponentId: r.exportComponentId ?? "",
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

/** 构造 OP_ENV_SET Request 字节；供 WASM 实例池等无客户端包装的调用方注入 env。 */
export function encodeEnvRequest(entries: EnvEntryInit[]): Uint8Array {
  return toBinary(RequestSchema, create(RequestSchema, { wantProgress: true,
    op: Op.ENV_SET,
    envEntries: entries.map(encodeEnvEntry),
  }));
}

/** 创建共用 client。transport 由 JS/WASM 初始化路径注入；多个 transport 时 env 对每个都注入。 */
export function createDanAnyClient(
  transports: Transport | Transport[],
  options?: EnvOptionsInit,
): DanAnyClient {
  const transportList = Array.isArray(transports) ? transports : [transports];
  const transport = transportList[0];
  const pluginModules = new Map<string, ComponentModule>();
  // exportComponentId → 注册它的 ComponentModule（含 set_progress_callback）。
  const exportModules = new Map<string, ComponentModule>();
  const importModules = new Map<string, ComponentModule>();
  let envSnapshot: EnvEntryInit[] = [];
  // 统一进度：最近一次快照 + 监听器。各 op 解码响应时都会喂这里；
  // WASM 上这是宿主能看到的唯一进度视图（执行中无法回调）。
  let lastProgress: ProgressState | undefined;
  /** JS 子路径组件独立实例的导入进度快照；优先于主实例字节快照。 */
  let bridgedProgress: ProgressState | undefined;
  const progressListeners = new Set<(state: ProgressState) => void>();
  // revision 是「每个 MoonBit 模块实例」内的计数器：JS 包里各子路径是独立实例，
  // 跨来源比较 revision 没有意义，所以按来源去重、按观测顺序取最新。
  const lastRevision = new Map<string, bigint>();
  // detect 由客户端编排、自己发布聚合进度；期间抑制底层 stream 的 STREAM 快照，
  // 否则会覆盖「已测试/总数 + 当前适配器」的聚合视图。
  let suppressMainProgress = 0;
  const observe = (resp: { progressState?: ProgressState }, source = "main"): void => {
    const state = resp.progressState;
    if (!state) return;
    if (source === "main" && suppressMainProgress > 0) return;
    // 没有运行过的快照（全默认）不算进度。
    if (state.operation === 0) return;
    const previous = lastRevision.get(source);
    if (previous !== undefined && state.revision <= previous) return;
    lastRevision.set(source, state.revision);
    lastProgress = state;
    for (const listener of progressListeners) listener(state);
  };
  /** 分片预算：数字固定；auto/缺省按总量放大（records 与 batches 两种口径）。 */
  const resolveBudget = (
    requested: ProgressStepUnits | undefined,
    total: number,
    kind: "records" | "batches",
  ): number => {
    if (typeof requested === "number") return Math.max(1, Math.trunc(requested));
    if (kind === "batches") return Math.max(1, Math.ceil(total / 200));
    return total > 20000 ? Math.max(100, Math.ceil(total / 200)) : 100;
  };

  /** 通用 ABI 作业循环：首请求已带 jobBudgetUnits；IN_PROGRESS → JOB_STEP，异常时 ABORT。 */
  const runJobLoop = (
    initialRequest: Uint8Array,
    requestedBudget: ProgressStepUnits | undefined,
    emit: () => void,
    kind: "records" | "batches" = "records",
  ) => {
    let resp = statusOf(transport.process(initialRequest), observe);
    let budget = typeof requestedBudget === "number"
      ? Math.max(1, Math.trunc(requestedBudget))
      : 100;
    try {
      while (resp.status === 2) {
        emit();
        if (typeof requestedBudget !== "number") {
          const total = Number(resp.progressState?.total ?? 0n);
          if (total > 0) budget = resolveBudget("auto", total, kind);
        }
        resp = statusOf(transport.process(toBinary(RequestSchema, create(RequestSchema, {
          wantProgress: true,
          op: Op.JOB_STEP,
          jobHandle: resp.jobHandle ?? 0,
          jobBudgetUnits: budget,
        }))), observe);
      }
    } catch (error) {
      if (resp.jobHandle) {
        try {
          transport.process(toBinary(RequestSchema, create(RequestSchema, {
            op: Op.JOB_ABORT,
            jobHandle: resp.jobHandle,
          })));
        } catch {
          // 忽略清理失败。
        }
      }
      throw error;
    }
    return resp;
  };

  /** export/plugin 的组件作业：COMPONENT_CALL + jobBudgetUnits → JOB_STEP。 */
  const runAbiJob = (
    componentId: string,
    abiPayload: Uint8Array,
    budget: ProgressStepUnits | undefined,
    emit: () => void,
  ): Uint8Array => {
    const initialBudget = typeof budget === "number" ? Math.max(1, Math.trunc(budget)) : 100;
    const resp = runJobLoop(toBinary(RequestSchema, create(RequestSchema, {
      wantProgress: true,
      op: Op.COMPONENT_CALL,
      componentId,
      componentPayload: abiPayload,
      jobBudgetUnits: initialBudget,
    })), budget, emit, "records");
    return resp.componentResult ?? new Uint8Array(0);
  };

  /** 统一导入会话：OPEN → PUSH* → FINISH → PULL* → CLOSE，返回 ImportBatch 字节（不解码）。 */
  const runImportSession = async (
    input: BinaryInput,
    adapterId: string,
    options?: ImportOptionsInit,
  ): Promise<Uint8Array> => {
    bridgedProgress = undefined;
    // 统一 Import Session（BATCH）：分块 push → finish → 分块 pull → 完整 ImportBatch。
    // 与旧帧流路径不同：origins/权重/preservation 等元数据全部保留，且不默认去重。
    const { bytes, filename } = await normalizeInput(input);
    const total = options?.totalBytes ?? bytes.length;
    // record ID 种子：显式 seed 优先；未提供（import_seed==0）则由 core 在 finish 时
    // 按输入字节 SHA-256 派生。TS 侧不做哈希，避免依赖 WebCrypto。
    const seed = options?.seed ?? 0n;
    const regs = options?.adapters && options.adapters.length > 0
      ? options.adapters
      : [{ id: adapterId, platform: "unknown", carrier: "unknown", canImport: true }];
    const registrations = regs.map(buildRegistration);
    const createdAtMs = options?.createdAtMs ?? 0n;
    const common = {
      wantProgress: true,
      adapterRegistrations: registrations,
      createdAtMs,
    };
    const attachment = options?.attachment === "original"
      ? ImportAttachment.ORIGINAL
      : options?.attachment === "normalized"
        ? ImportAttachment.NORMALIZED
        : ImportAttachment.NONE;
    const opened = statusOf(transport.process(toBinary(RequestSchema, create(RequestSchema, {
      ...common,
      op: Op.IMPORT_OPEN,
      importConfig: create(ImportConfigSchema, {
        adapterId,
        sourceFilename: filename,
        codec: options?.codecHint ? CODEC_MAP[options.codecHint] : undefined,
        jobIndex: options?.jobIndex ?? 0,
        totalBytes: BigInt(Math.trunc(total)),
        output: ImportOutput.BATCH,
        attachment,
        dedupe: options?.dedupe ?? false,
        importSeed: seed,
      }),
    }))), observe);
    const handle = opened.importHandle!;
    try {
      const chunkSize = Math.max(1, options?.chunkSize ?? 64 * 1024);
      let read = 0;
      for (let off = 0; off < bytes.length; off += chunkSize) {
        const chunk = bytes.subarray(off, Math.min(off + chunkSize, bytes.length));
        statusOf(transport.process(toBinary(RequestSchema, create(RequestSchema, {
          ...common,
          op: Op.IMPORT_PUSH,
          importHandle: handle,
          importChunk: chunk,
        }))), observe);
        read = off + chunk.length;
        options?.onProgress?.({
          readBytes: read,
          totalBytes: total,
          ratio: total > 0 ? read / total : undefined,
          state: lastProgress,
        });
      }
      let finished = statusOf(transport.process(toBinary(RequestSchema, create(RequestSchema, {
        ...common,
        op: Op.IMPORT_FINISH,
        importHandle: handle,
        jobBudgetUnits: options?.onProgress ? 1 : 0,
      }))), observe);
      // job 框架：FINISH 若返回 IN_PROGRESS，先跑完作业步再 PULL。
      // 注意：这只让出去重/序列化阶段；解析本身仍是一次性的（增量解析性能不达标未实现）。
      if (finished.status === 2 && options?.onProgress) {
        finished = runJobLoop(
          toBinary(RequestSchema, create(RequestSchema, {
            wantProgress: true,
            op: Op.JOB_STEP,
            jobHandle: finished.jobHandle ?? 0,
            jobBudgetUnits: 1,
          })),
          1,
          () => options.onProgress!({
            readBytes: total,
            totalBytes: total,
            ratio: 1,
            state: lastProgress,
          }),
          "records",
        );
      }
      const importMod = importModules.get(adapterId);
      const importSnapshot = importMod?.progress_snapshot?.();
      if (importSnapshot && importSnapshot.length > 0) {
        const snap = fromBinary(ProgressStateSchema, importSnapshot);
        bridgedProgress = snap;
        observe({ progressState: snap }, adapterId);
      }
      const parts: Uint8Array[] = [];
      let done = finished.importDone ?? false;
      while (!done) {
        const pulled = statusOf(transport.process(toBinary(RequestSchema, create(RequestSchema, {
          wantProgress: true,
          op: Op.IMPORT_PULL,
          importHandle: handle,
          importMaxBytes: 0,
        }))), observe);
        if (pulled.importOutput && pulled.importOutput.length > 0) {
          parts.push(pulled.importOutput);
        }
        done = pulled.importDone ?? false;
        if (!pulled.importOutput || pulled.importOutput.length === 0) break;
      }
      return concatBytes(parts);
    } finally {
      try {
        transport.process(toBinary(RequestSchema, create(RequestSchema, {
          op: Op.IMPORT_CLOSE,
          importHandle: handle,
        })));
      } catch {
        // 清理失败不覆盖原始错误。
      }
    }
  };

  /** 合并多个 ImportBatch，返回合并后的字节（不解码）。merge()/mergeBytes() 共用。 */
  const runMerge = (
    batches: (ImportBatch | Uint8Array)[],
    options: {
      dedupe?: boolean;
      progressStepUnits?: ProgressStepUnits;
      onProgress?: (p: { processed: number; total: number; state?: ProgressState }) => void;
    } | undefined,
  ): Uint8Array => {
    bridgedProgress = undefined;
    const input = batches.map(batchBytes);
    if (!options?.onProgress || input.length <= 1) {
      const request = toBinary(RequestSchema, create(RequestSchema, {
        wantProgress: true,
        op: Op.MERGE_BATCHES,
        mergeBatchBytes: input,
        mergeDedupe: options?.dedupe ?? false,
      }));
      const resp = statusOf(transport.process(request), observe);
      if (!resp.batch) {
        throw new Error(`dan-any: merge 未返回 ImportBatch${resp.error ? `: ${resp.error}` : ""}`);
      }
      return resp.batch;
    }
    // 分片合并：processed/total 以输入批次为单位；结果从 job 的 componentResult 取。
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
    const resp = runJobLoop(toBinary(RequestSchema, create(RequestSchema, {
      wantProgress: true,
      op: Op.MERGE_BATCHES,
      mergeBatchBytes: input,
      mergeDedupe: options?.dedupe ?? false,
      jobBudgetUnits: budget,
    })), budget, emit, "batches");
    const bytes = resp.componentResult ?? resp.batch;
    if (!bytes) {
      throw new Error(`dan-any: merge 未返回 ImportBatch${resp.error ? `: ${resp.error}` : ""}`);
    }
    emit();
    return bytes;
  };

  const client: DanAnyClient = {
    abiVersion() {
      return transport.abiVersion();
    },
    process(request) {
      const bytes = transport.process(request);
      try {
        observe(fromBinary(ResponseSchema, bytes));
      } catch {
        // 非 Response 的原始字节由调用方自己处理。
      }
      return bytes;
    },
    progress() {
      if (bridgedProgress) return bridgedProgress;
      if (!lastProgress) {
        const request = toBinary(RequestSchema, create(RequestSchema, { wantProgress: true, op: Op.PROGRESS_QUERY }));
        statusOf(transport.process(request), observe);
      }
      return lastProgress;
    },
    onProgress(cb) {
      progressListeners.add(cb);
      return () => progressListeners.delete(cb);
    },
    async detect(input: BinaryInput, options?: DetectOptionsInit) {
      // 逐个适配器调用它的 <id>:detect 组件（与 core detect_all / CLI 同一判定），
      // 命中后由调用方的 import 解析一次。只有 detect 组件缺失时才由本层
      // （适配器的上层调用方）回退到流式试导入；适配器自身不做这种伪装。
      const { bytes, filename } = await normalizeInput(input);
      let regs = (options?.adapters ?? []).map(buildRegistration);
      // 用 filename/URL/contentType 给候选排序：更具体的 adapter 先试，减少大文件试错。
      // 无提示或全部同分时保持宿主传入顺序。
      const sourceText = `${filename ?? ""} ${options?.filename ?? ""} ${options?.url ?? ""} ${options?.contentType ?? ""}`.toLowerCase();
      if (sourceText.trim() !== "") {
        const hintScore = (reg: AdapterRegistrationInit): number => {
          const id = reg.id.toLowerCase();
          const slug = id.startsWith("dan_any.adapter.") ? id.slice(16) : id;
          const platform = (reg.platform ?? "").toLowerCase();
          const carrier = (reg.carrier ?? "").toLowerCase();
          let value = 0;
          if (slug && sourceText.includes(slug)) {
            value = 8;
          } else if (sourceText.includes(id)) {
            value = 7;
          } else if (platform && sourceText.includes(platform)) {
            value = 4;
          }
          if (
            carrier &&
            (sourceText.includes(`.${carrier}`) ||
              sourceText.includes(`/${carrier}`) ||
              sourceText.includes(`;${carrier}`))
          ) {
            value = value > 0 ? value + 2 : 2;
          }
          return value;
        };
        regs = regs
          .map((reg, index) => ({ reg, index, value: hintScore(reg) }))
          .sort((a, b) => b.value - a.value || a.index - b.index)
          .map((entry) => entry.reg);
      }
      const total = regs.length;
      const candidates: DetectResult["candidates"] = [];
      let detectRevision = 0n;
      const publish = (args: {
        processed: number;
        total: number;
        componentId: string;
        phase: number;
      }) => {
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
      /** 上层兜底：detect 组件不可用时，用试导入判断（仅此一处）。 */
      const trialImportHit = (regId: string): boolean => {
        const stream = client.createStream(regId, {
          filename,
          codec: options?.codecHint,
          adapters: options?.adapters,
        });
        try {
          stream.push(bytes);
          const count = stream.finish();
          stream.close();
          return count > 0;
        } catch {
          stream.close();
          return false;
        }
      };
      let tested = 0;
      suppressMainProgress += 1;
      try {
        for (let i = 0; i < regs.length; i++) {
          const reg = regs[i]!;
          publish({
            processed: i,
            total,
            componentId: reg.id,
            phase: ProgressPhase.DETECT,
          });
          const detectId = reg.detectComponentId;
          let hit = false;
          let usedFallback = false;
          if (reg.canDetect && detectId.length > 0) {
            try {
              const resp = statusOf(transport.process(toBinary(RequestSchema, create(RequestSchema, {
                wantProgress: true,
                op: Op.COMPONENT_CALL,
                componentId: detectId,
                componentPayload: frameOf(detectId, bytes),
              }))), observe);
              const result = resp.componentResult;
              hit = !!result && result.length > 0 && result[0] === 1;
            } catch {
              // 组件缺失（JS 未注册 / WASM 不在内置表）：交给上层兜底。
              usedFallback = true;
            }
          } else {
            usedFallback = true;
          }
          if (usedFallback) {
            hit = trialImportHit(reg.id);
          }
          if (hit) {
            candidates.push({
              adapterId: reg.id,
              format: reg.carrier || "unknown",
              platform: reg.platform || "unknown",
              confidence: 1,
              codec: options?.codecHint ?? "none",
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
      return { candidates, codec: options?.codecHint ?? "none", originalSize: bytes.length, normalizedSize: bytes.length, error: undefined } as DetectResult;
    },
    async import(input: BinaryInput, adapterId: string, options?: ImportOptionsInit) {
      return fromBinary(ImportBatchSchema, await runImportSession(input, adapterId, options));
    },
    async importBytes(input: BinaryInput, adapterId: string, options?: ImportOptionsInit) {
      return runImportSession(input, adapterId, options);
    },
    batchSummary(batch, options) {
      const resp = statusOf(transport.process(toBinary(RequestSchema, create(RequestSchema, {
        wantProgress: true,
        op: Op.BATCH_SUMMARY,
        batch: batchBytes(batch),
        batchSummaryInclude: options?.include ?? [],
      }))), observe);
      const s = resp.batchSummary;
      if (!s) {
        throw new Error("dan-any: batchSummary 未返回摘要");
      }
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
    projectBatch(batch, projection) {
      const resp = statusOf(transport.process(toBinary(RequestSchema, create(RequestSchema, {
        wantProgress: true,
        op: Op.BATCH_PROJECT,
        batch: batchBytes(batch),
        projection: create(BatchProjectionSchema, {
          topLevelFields: projection.topLevelFields ?? [],
          recordFields: projection.recordFields ?? [],
          originFields: projection.originFields ?? [],
          linkFields: projection.linkFields ?? [],
        }),
      }))), observe);
      if (!resp.batch) {
        throw new Error("dan-any: projectBatch 未返回字节");
      }
      return resp.batch;
    },
    splitBatch(batch, options) {
      const resp = statusOf(transport.process(toBinary(RequestSchema, create(RequestSchema, {
        wantProgress: true,
        op: Op.SPLIT_BATCH,
        batch: batchBytes(batch),
        splitBatch: {
          recordsPerChunk: options.recordsPerChunk,
          mode: options.mode === "fullMetadata" ? 1 : 0,
        },
      }))), observe);
      return resp.splitChunks;
    },
    merge(batches, options) {
      return fromBinary(ImportBatchSchema, runMerge(batches, options));
    },
    mergeBytes(batches, options) {
      return runMerge(batches, options);
    },
    export(batch, adapterId, adapters, options) {
      bridgedProgress = undefined;
      // 通过 component_call 调用已注册的 transformer 组件；未注册时给出明确错误。
      const reg = (adapters ?? []).find(r =>
        r.id === adapterId || r.exportComponentId === adapterId ||
        r.id.replace("dan_any.adapter.", "dan_any.transformer.") === adapterId,
      );
      const cid = reg?.exportComponentId || adapterId;
      // 真实增量进度：把回调注入到 transformer 所在的 MoonBit 模块实例
      // （与 plugin 通道同构：同实例 set_progress_callback → report_current）。
      const mod = exportModules.get(cid);
      const jobCapable = !!((mod as ComponentModule & { component_export_job?: unknown })?.component_export_job) || transport.jobs === true;
      let lastEmitted = -1;
      const setCb = options?.onProgress && !jobCapable ? mod?.set_progress_callback : undefined;
      if (setCb) {
        setCb((processed, total) => {
          lastEmitted = processed;
          // 同步回调发生在响应之前：向该组件模块取当前快照，事件里就能带上阶段。
          const snapshot = mod?.progress_snapshot?.();
          if (snapshot && snapshot.length > 0) {
            observe({ progressState: fromBinary(ProgressStateSchema, snapshot) }, cid);
          }
          options.onProgress!({ processed, total, state: lastProgress });
        });
      }
      const beforeRevision = lastProgress?.revision ?? 0n;
      // registerComponentModule 的 handler 会 unframe(u32_be(id_len)+id+payload)。
      const body = batchBytes(batch);
      // 协同让出：可分片组件按预算推进，每片把统一进度交给监听器。
      // 不传 onProgress 时仍走一次调用（零开销）。
      if (options?.onProgress) {
        const emit = () => {
          if (!lastProgress) return;
          options.onProgress!({
            processed: Number(lastProgress.processed),
            total: Number(lastProgress.total),
            state: lastProgress,
          });
        };
        const jobModule = mod as (ComponentModule & {
          component_export_job?: (bytes: Uint8Array) => Uint8Array;
          component_export_step?: (budget: number) => Uint8Array;
          component_export_abort?: () => void;
        }) | undefined;
        if (jobModule?.component_export_job && jobModule.component_export_step) {
          const head = jobModule.component_export_job(body);
          const total = head.length === 4
            ? new DataView(head.buffer, head.byteOffset, 4).getUint32(0, false)
            : 0;
          if (total > 0) {
            const budget = resolveBudget(options.progressStepUnits, total, "records");
            let lastRev = -1n;
            const emitOnce = () => {
              if (!lastProgress || lastProgress.revision === lastRev) return;
              lastRev = lastProgress.revision;
              emit();
            };
            let step = jobModule.component_export_step(budget);
            while (step.length > 0 && step[0] === 0) {
              const snapshot = mod?.progress_snapshot?.();
              if (snapshot && snapshot.length > 0) {
                observe({ progressState: fromBinary(ProgressStateSchema, snapshot) }, cid);
              }
              emitOnce();
              step = jobModule.component_export_step(budget);
            }
            const finalSnapshot = mod?.progress_snapshot?.();
            if (finalSnapshot && finalSnapshot.length > 0) {
              observe({ progressState: fromBinary(ProgressStateSchema, finalSnapshot) }, cid);
            }
            emitOnce();
            if (step.length === 0 || step[0] !== 1) {
              jobModule.component_export_abort?.();
              throw new Error(`dan-any: 导出分片失败: ${cid}`);
            }
            return step.subarray(1);
          }
        }
        if (transport.jobs) {
          const result = runAbiJob(cid, frameOf(cid, body), options.progressStepUnits, emit);
          if (result.length === 0) {
            throw new Error(`dan-any: 导出分片未返回结果: ${cid}`);
          }
          emit();
          return result;
        }
      }
      const frame = frameOf(cid, body);
      const req = toBinary(RequestSchema, create(RequestSchema, { wantProgress: true,
        op: Op.COMPONENT_CALL,
        componentId: cid,
        componentPayload: frame,
      }));
      try {
        const resp = statusOf(transport.process(req), observe);
        if (!resp.componentResult || resp.componentResult.length === 0) {
          throw new Error(`dan-any: transformer 未注册: \{cid}`);
        }
        // JS 包子路径是独立 MoonBit 模块实例：它的进度状态要向该模块取。
        const moduleSnapshot = mod?.progress_snapshot?.();
        if (moduleSnapshot && moduleSnapshot.length > 0) {
          observe({ progressState: fromBinary(ProgressStateSchema, moduleSnapshot) }, cid);
        }
        // WASM 没有同步回调：用本次调用带回的快照补一次最终事件（JS 上多一次幂等事件）。
        if (
          options?.onProgress &&
          lastProgress &&
          lastProgress.revision > beforeRevision &&
          Number(lastProgress.processed) > lastEmitted
        ) {
          options.onProgress({
            processed: Number(lastProgress.processed),
            total: Number(lastProgress.total),
            state: lastProgress,
          });
        }
        return resp.componentResult;
      } finally {
        // 清理回调，避免后续无 onProgress 的导出继续触发上一次监听。
        if (setCb) setCb(() => {});
      }
    },
    async convert(input: BinaryInput, options: ConvertOptionsInit) {
      // 旧 OP_CONVERT 已删除：先 import 再按目标 transformer 子路径导出。
      // 从注册信息推导输入 adapter：transformer id 对应 adapter id（dan_any.transformer.X → dan_any.adapter.X）。
      const adapterId = options.adapters?.find(r =>
        r.id === options.to ||
        r.exportComponentId === options.to ||
        r.id.replace("dan_any.adapter.", "dan_any.transformer.") === options.to
      )?.id ?? options.to.replace("dan_any.transformer.", "dan_any.adapter.");
      const batch = await this.import(input, adapterId, {
        adapters: options.adapters,
        codecHint: options.detectOptions?.codecHint,
        filename: options.detectOptions?.filename,
        totalBytes: options.totalBytes,
        onProgress: options.onProgress,
        disableRecordStream: true,
      } as ImportOptionsInit);
      // 真正导出：调用目标 transformer 组件（与 export 同一路径）。
      // transformer 未注册时保留 batch 并返回空 bytes（兼容只关注 import 结果的调用方）。
      let bytes = new Uint8Array(0);
      try {
        bytes = this.export(batch, options.to, options.adapters, {
          onProgress: options.onProgress
            ? (p) => options.onProgress!({ ...p })
            : undefined,
        });
      } catch {
        // 见上方说明。
      }
      return {
        batch,
        bytes,
        inputAdapterId: adapterId,
        inputFormat: options.adapters?.find(r => r.id === adapterId)?.carrier ?? "",
        outputTransformerId: options.to,
        outputFormat: "",
      } as ConvertResult;
    },
    validate(batch) {
      const request = toBinary(
        RequestSchema,
        create(RequestSchema, { wantProgress: true, op: Op.VALIDATE, batch: batchBytes(batch) }),
      );
      return statusOf(transport.process(request), observe).errors;
    },
    plugin(pluginId, method, config, batch, options) {
      bridgedProgress = undefined;
      // 真实增量进度：直接向插件模块注入回调（与计算同一模块实例）。
      let lastPluginEmitted = -1;
      const pluginJobCapable = !!((pluginModules.get(pluginId) as ComponentModule & { component_call_job?: unknown })?.component_call_job) || transport.jobs === true;
      if (options?.onProgress && !pluginJobCapable) {
        pluginModules.get(pluginId)?.set_progress_callback?.((processed, total) => {
          lastPluginEmitted = processed;
          const snapshot = pluginModules.get(pluginId)?.progress_snapshot?.();
          if (snapshot && snapshot.length > 0) {
            observe({ progressState: fromBinary(ProgressStateSchema, snapshot) }, pluginId);
          }
          options.onProgress!({ processed, total, ratio: total > 0 ? processed / total : undefined, state: lastProgress });
        });
      }
      const pluginRequest = toBinary(
        PluginRequestSchema,
        create(PluginRequestSchema, {
          pluginId,
          method,
          config: pluginPayloadBytes(config, "config"),
          batch: pluginPayloadBytes(batch, "batch"),
          createdAtMs: options?.createdAtMs ?? 0n,
          wantProgress: !!options?.onProgress,
          envEntries: envSnapshot.map(encodeEnvEntry),
        }),
      );
      const request = toBinary(
        RequestSchema,
        create(RequestSchema, { wantProgress: true,
          op: Op.COMPONENT_CALL,
          componentId: pluginId,
          componentPayload: pluginRequest,
        }),
      );
      const beforeRevision = lastProgress?.revision ?? 0n;
      // 可分片插件：与导出同一套让出循环（JS 直调模块、WASM 走作业协议）。
      if (options?.onProgress) {
        const emit = () => {
          if (!lastProgress) return;
          options.onProgress!({
            processed: Number(lastProgress.processed),
            total: Number(lastProgress.total),
            ratio: lastProgress.total > 0n ? Number(lastProgress.processed) / Number(lastProgress.total) : undefined,
            state: lastProgress,
          });
        };
        const pluginModule = pluginModules.get(pluginId) as (ComponentModule & {
          component_call_job?: (bytes: Uint8Array) => Uint8Array;
          component_call_step?: (budget: number) => Uint8Array;
          component_call_abort?: () => void;
        }) | undefined;
        if (pluginModule?.component_call_job && pluginModule.component_call_step) {
          const head = pluginModule.component_call_job(pluginRequest);
          const total = head.length === 4
            ? new DataView(head.buffer, head.byteOffset, 4).getUint32(0, false)
            : 0;
          if (total > 0) {
            const budget = resolveBudget(options.progressStepUnits, total, "records");
            let lastRev = -1n;
            const emitOnce = () => {
              if (!lastProgress || lastProgress.revision === lastRev) return;
              lastRev = lastProgress.revision;
              emit();
            };
            let step = pluginModule.component_call_step(budget);
            while (step.length > 0 && step[0] === 0) {
              const snapshot = pluginModule.progress_snapshot?.();
              if (snapshot && snapshot.length > 0) {
                observe({ progressState: fromBinary(ProgressStateSchema, snapshot) }, pluginId);
              }
              emitOnce();
              step = pluginModule.component_call_step(budget);
            }
            const finalSnapshot = pluginModule.progress_snapshot?.();
            if (finalSnapshot && finalSnapshot.length > 0) {
              observe({ progressState: fromBinary(ProgressStateSchema, finalSnapshot) }, pluginId);
            }
            emitOnce();
            if (step.length === 0 || step[0] !== 1) {
              pluginModule.component_call_abort?.();
              throw new Error(`dan-any: 插件分片失败: ${pluginId}.${method}`);
            }
            return fromBinary(PluginResponseSchema, step.subarray(1)) as PluginResponse;
          }
        }
        if (transport.jobs) {
          const result = runAbiJob(pluginId, pluginRequest, options.progressStepUnits, emit);
          if (result.length === 0) throw new Error(`dan-any 插件 ${pluginId} 未返回 component_result`);
          const pluginResponse = fromBinary(PluginResponseSchema, result) as PluginResponse;
          if (pluginResponse.status !== PluginStatus.OK) {
            throw new Error(
              `dan-any 插件 ${pluginId}.${method} 错误 ${pluginResponse.status}: ${pluginResponse.error || "unknown"}`,
            );
          }
          emit();
          return pluginResponse;
        }
      }
      const resp = statusOf(transport.process(request), observe);
      const pluginSnapshot = pluginModules.get(pluginId)?.progress_snapshot?.();
      if (pluginSnapshot && pluginSnapshot.length > 0) {
        observe({ progressState: fromBinary(ProgressStateSchema, pluginSnapshot) }, pluginId);
      }
      const result = resp.componentResult;
      if (!result) {
        throw new Error(`dan-any 插件 ${pluginId} 未返回 component_result`);
      }
      const pluginResponse = fromBinary(PluginResponseSchema, result) as PluginResponse;
      if (pluginResponse.status !== PluginStatus.OK) {
        throw new Error(
          `dan-any 插件 ${pluginId}.${method} 错误 ${pluginResponse.status}: ${pluginResponse.error || "unknown"}`,
        );
      }
      if (
        options?.onProgress &&
        lastProgress &&
        lastProgress.revision > beforeRevision &&
        Number(lastProgress.processed) > lastPluginEmitted
      ) {
        options.onProgress({
          processed: Number(lastProgress.processed),
          total: Number(lastProgress.total),
          ratio: lastProgress.total > 0n ? Number(lastProgress.processed) / Number(lastProgress.total) : undefined,
          state: lastProgress,
        });
      }
      return pluginResponse;
    },
    createStream(adapterId: string, options?: StreamOptionsInit): DanAnyStream {
      const registrations = (options?.adapters ?? []).map(buildRegistration);
      const createdAtMs = options?.createdAtMs ?? 0n;
      const request = toBinary(
        RequestSchema,
        create(RequestSchema, {
          wantProgress: true,
          op: Op.IMPORT_OPEN,
          adapterRegistrations: registrations,
          createdAtMs,
          importConfig: create(ImportConfigSchema, {
            adapterId,
            sourceFilename: options?.filename,
            codec: options?.codec ? CODEC_MAP[options.codec] : undefined,
            jobIndex: options?.jobIndex ?? 0,
            totalBytes: BigInt(Math.trunc(options?.totalBytes ?? 0)),
            output: ImportOutput.FRAMES,
            attachment: ImportAttachment.NONE,
            dedupe: false,
            importSeed: options?.seed ?? 0n,
            processorPluginId: options?.processor?.pluginId ?? "",
            processorMethod: options?.processor?.method ?? "",
            processorConfig: options?.processor?.config ?? new Uint8Array(0),
            disableRecordStream: options?.disableRecordStream ?? false,
            chunkSize: options?.chunkSize ?? 0,
            seenStrict: options?.seenStrict ?? [],
            seenContent: options?.seenContent ?? [],
          }),
        }),
      );
      const handle = statusOf(transport.process(request), observe).importHandle!;
      let localRead = 0n;
      let closed = false;
      const call = (init: Partial<Parameters<typeof create<typeof RequestSchema>>[1]>): ReturnType<typeof statusOf> => {
        const req = toBinary(RequestSchema, create(RequestSchema, {
          wantProgress: true,
          importHandle: handle,
          adapterRegistrations: registrations,
          createdAtMs,
          ...init,
        }));
        return statusOf(transport.process(req), observe);
      };
      // SQLite 有界路径：宿主字节存储组件（MoonBit 按需范围读，不驻留整库）。
      if (options?.byteStore) {
        const store = options.byteStore;
        const storeId = `dan-any:store:${handle}`;
        transport.registerComponent(storeId, (raw) => {
          // 兼容两种 ABI 帧：裸 payload，或 u32_be(id_len)+id+u64_be(seed)+payload 包装。
          let payload = raw;
          if (raw.length >= 4) {
            const idLen = new DataView(raw.buffer, raw.byteOffset, raw.byteLength).getUint32(0, false);
            if (idLen > 0 && idLen < 256 && 4 + idLen + 8 <= raw.length &&
                new TextDecoder().decode(raw.subarray(4, 4 + idLen)) === storeId) {
              payload = raw.subarray(4 + idLen + 8);
            }
          }
          if (payload.length === 1 && payload[0] === 0) {
            const out = new Uint8Array(8);
            new DataView(out.buffer).setBigUint64(0, BigInt(store.byteLength()), false);
            return out;
          }
          if (payload.length === 13 && payload[0] === 1) {
            const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
            const offset = Number(view.getBigUint64(1, false));
            const length = view.getUint32(9, false);
            return store.readRange(offset, length);
          }
          return new Uint8Array(0);
        });
        call({ op: Op.IMPORT_SET_STORE, streamStoreComponentId: storeId });
      }
      return {
        handle,
        push(chunk: Uint8Array) {
          if (closed) throw new Error("dan-any stream 已关闭");
          if (!options?.onProgress && !options?.byteStore) {
            call({ op: Op.IMPORT_PUSH, importChunk: chunk });
            return;
          }
          let read = Number(localRead);
          const total = options?.totalBytes ?? 0;
          if (options?.byteStore) {
            options.byteStore.push(chunk);
            read += chunk.length;
          } else {
            const resp = call({ op: Op.IMPORT_PUSH, importChunk: chunk });
            read = Number(resp.progressRead ?? read);
          }
          localRead = BigInt(read);
          if (options?.onProgress) {
            options.onProgress({
              readBytes: read,
              totalBytes: total,
              ratio: total > 0 ? read / total : undefined,
              state: lastProgress,
            });
          }
        },
        finish(): number {
          if (closed) throw new Error("dan-any stream 已关闭");
          const resp = call({ op: Op.IMPORT_FINISH });
          return resp.importRecordCount ?? 0;
        },
        pull(maxBytes = 0): Uint8Array {
          if (closed) throw new Error("dan-any stream 已关闭");
          // 默认拉走全部输出帧（多次 PULL 直到空），与 core pull(0) 的语义一致。
          const chunks: Uint8Array[] = [];
          if (maxBytes > 0) {
            return call({ op: Op.IMPORT_PULL, importMaxBytes: maxBytes }).importOutput ?? new Uint8Array(0);
          }
          while (true) {
            const part = call({ op: Op.IMPORT_PULL, importMaxBytes: 0 }).importOutput;
            if (!part || part.length === 0) break;
            chunks.push(part);
          }
          return concatBytes(chunks);
        },
        close() {
          if (closed) return;
          closed = true;
          if (options?.byteStore) options.byteStore.close?.();
          call({ op: Op.IMPORT_CLOSE });
        },
      };
    },
    registerAdapterComponent(id, handler) {
      transport.registerComponent(id, handler);
    },
    registerComponentModule(id, component) {
      // ABI 帧：u32_be(id_len) + id + u64_be(seed) + input。detect/import/export 共用此帧，
      // 但 payload 里没有 op 标记，旧实现"import 优先"会把 detect/export 误分发。
      // 这里按 role 注册到互不冲突的 key，彻底消除误分发。
      const unframe = (payload: Uint8Array): { seed: bigint; body: Uint8Array } => {
        const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
        const idLen = view.getUint32(0, false);
        const seed = view.getBigUint64(4 + idLen, false);
        return { seed, body: payload.subarray(4 + idLen + 8) };
      };
      const importId = id;
      const detectId = `${id}:detect`;
      const transformerId = id.startsWith("dan_any.adapter.")
        ? `dan_any.transformer.${id.slice("dan_any.adapter.".length)}`
        : `dan_any.transformer.${id}`;

      if (component.component_import) {
        importModules.set(id, component);
        transport.registerComponent(importId, (payload) => {
          const f = unframe(payload);
          return component.component_import!(f.body, f.seed);
        });
      }
      if (component.component_detect) {
        transport.registerComponent(detectId, (payload) => {
          const hit = component.component_detect!(unframe(payload).body);
          return new Uint8Array([hit ? 1 : 0]);
        });
      }
      if (component.component_export) {
        exportModules.set(transformerId, component);
        transport.registerComponent(transformerId, (payload) => component.component_export!(unframe(payload).body));
      }

      // component_info() 返回 "id|platform|carrier"，用于填充必须的注册元数据。
      let platform = "";
      let carrier = "";
      if (component.component_info) {
        try {
          const parts = new TextDecoder().decode(component.component_info()).split("|");
          if (parts.length >= 3) {
            platform = parts[1];
            carrier = parts[2];
          }
        } catch {
          // component_info 解析失败不影响注册；调用方仍可覆盖 platform/carrier。
        }
      }

      return {
        id,
        componentId: importId,
        detectComponentId: component.component_detect ? detectId : "",
        exportComponentId: component.component_export ? transformerId : "",
        platform,
        carrier,
        canDetect: !!component.component_detect,
        canImport: !!component.component_import,
        canExport: !!component.component_export,
      };
    },
    registerPluginModule(id, module) {
      pluginModules.set(id, module);
      if (!module.component_call) {
        throw new TypeError(`dan-any: 插件模块 ${id} 缺少 component_call`);
      }
      // OP_COMPONENT_CALL 直接透传 component_payload（PluginRequest 二进制），无 id 帧前缀。
      transport.registerComponent(id, (payload) => module.component_call!(payload));
    },
    setEnv(entries) {
      envSnapshot = [...entries];
      const request = toBinary(RequestSchema, create(RequestSchema, { wantProgress: true,
        op: Op.ENV_SET,
        envEntries: entries.map(encodeEnvEntry),
      }));
      for (const t of transportList) {
        const resp = statusOf(t.process(request), observe);
        if (resp.status !== 0) throw new Error(`dan-any: env 注入失败 ${resp.status}`);
      }
    },
  };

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

