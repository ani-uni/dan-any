// DanAnyClient：JS 与 WASM 共用。唯一差异是注入的 Transport（初始化时决定）。

import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  RequestSchema,
  ResponseSchema,
  Op,
  InputSelectionSchema,
  AdapterRegistrationSchema,
  StreamConfigSchema,
  EnvEntrySchema,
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
import { DanmakuRecordSchema } from "./gen/dan_any/v3/danmaku_pb.js";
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
} from "./types.js";
import { normalizeInput } from "./io.js";

/** 传输层：JS 直接调用 MoonBit JS 产物；WASM 走 loader + 标量 ABI。 */
export interface Transport {
  abiVersion(): number;
  process(request: Uint8Array): Uint8Array;
  registerComponent(id: string, handler: ComponentHandler): void;
}

const CODEC_MAP: Record<string, Codec> = {
  unknown: Codec.UNKNOWN,
  none: Codec.NONE,
  gzip: Codec.GZIP,
  zlib: Codec.ZLIB,
  deflate: Codec.DEFLATE,
  brotli: Codec.BROTLI,
};

function statusOf(response: Uint8Array) {
  const resp = fromBinary(ResponseSchema, response);
  if (resp.status < 0) {
    throw new Error(`dan-any ABI 错误 ${resp.status}: ${resp.error ?? ""}`);
  }
  return resp;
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
  return toBinary(RequestSchema, create(RequestSchema, {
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
  let envSnapshot: EnvEntryInit[] = [];
  const client: DanAnyClient = {
    abiVersion() {
      return transport.abiVersion();
    },
    process(request) {
      return transport.process(request);
    },
    async detect(input: BinaryInput, options?: DetectOptionsInit) {
      // 旧 OP_DETECT 已删除：以注册 adapter 逐个尝试流式 OPEN/FINISH，命中者记录候选。
      const { bytes, filename } = await normalizeInput(input);
      const regs = (options?.adapters ?? []).map(buildRegistration);
      const candidates: DetectResult["candidates"] = [];
      for (const reg of regs) {
        const stream = createDanAnyClient(transport, { autoEnv: false }).createStream(reg.id, {
          filename,
          codec: options?.codecHint,
          adapters: options?.adapters,
        });
        try {
          stream.push(bytes);
          stream.finish();
          candidates.push({
            adapterId: reg.id,
            format: reg.carrier || "unknown",
            platform: reg.platform || "unknown",
            confidence: 1,
            codec: options?.codecHint ?? "none",
            evidence: "stream import succeeded",
          } as DetectResult["candidates"][number]);
          stream.close();
          break;
        } catch {
          stream.close();
        }
      }
      return { candidates, codec: options?.codecHint ?? "none", originalSize: bytes.length, normalizedSize: bytes.length, error: undefined } as DetectResult;
    },
    async importBatch(input: BinaryInput, adapterId: string, options?: ImportOptionsInit) {
      // 帧流 → ImportBatch：逐条帧解码后组装（帧格式为 varint length + DanmakuRecord protobuf）。
      const { bytes, filename } = await normalizeInput(input);
      // 未显式传 adapters 时，构造最小注册（依赖宿主已 registerAdapterComponent）。
      const regs = options?.adapters && options.adapters.length > 0
        ? options.adapters
        : [{ id: adapterId, platform: "unknown", carrier: "unknown", canImport: true }];
      const stream = createDanAnyClient(transport, { autoEnv: false }).createStream(adapterId, {
        filename,
        codec: options?.codecHint,
        adapters: regs,
        disableRecordStream: (options as ImportOptionsInit & { disableRecordStream?: boolean })?.disableRecordStream,
      });
      stream.push(bytes);
      stream.finish();
      const frames = stream.pull();
      stream.close();
      return decodeFramesToBatch(frames);
    },
    exportBatch(batch, adapterId, adapters, options) {
      // 通过 component_call 调用已注册的 transformer 组件；未注册时给出明确错误。
      const reg = (adapters ?? []).find(r =>
        r.id === adapterId || r.exportComponentId === adapterId ||
        r.id.replace("dan_any.adapter.", "dan_any.transformer.") === adapterId,
      );
      const cid = reg?.exportComponentId || adapterId;
      // 真实增量进度：把回调注入到 transformer 所在的 MoonBit 模块实例
      // （与 plugin 通道同构：同实例 set_progress_callback → report_current）。
      const mod = exportModules.get(cid);
      const setCb = options?.onProgress ? mod?.set_progress_callback : undefined;
      if (setCb) {
        setCb((processed, total) => {
          options.onProgress!({ processed, total });
        });
      }
      // registerComponentModule 的 handler 会 unframe(u32_be(id_len)+id+payload)。
      const body = batchBytes(batch);
      const idBytes = new TextEncoder().encode(cid);
      const frame = new Uint8Array(4 + idBytes.length + body.length);
      new DataView(frame.buffer).setUint32(0, idBytes.length, false);
      frame.set(idBytes, 4);
      frame.set(body, 4 + idBytes.length);
      const req = toBinary(RequestSchema, create(RequestSchema, {
        op: Op.COMPONENT_CALL,
        componentId: cid,
        componentPayload: frame,
      }));
      try {
        const resp = statusOf(transport.process(req));
        if (!resp.componentResult || resp.componentResult.length === 0) {
          throw new Error(`dan-any: transformer 未注册: \{cid}`);
        }
        return resp.componentResult;
      } finally {
        // 清理回调，避免后续无 onProgress 的导出继续触发上一次监听。
        if (setCb) setCb(() => {});
      }
    },
    async convert(input: BinaryInput, options: ConvertOptionsInit) {
      // 旧 OP_CONVERT 已删除：先 importBatch 再按目标 transformer 子路径导出。
      // 从注册信息推导输入 adapter：transformer id 对应 adapter id（dan_any.transformer.X → dan_any.adapter.X）。
      const adapterId = options.adapters?.find(r =>
        r.id === options.to ||
        r.exportComponentId === options.to ||
        r.id.replace("dan_any.adapter.", "dan_any.transformer.") === options.to
      )?.id ?? options.to.replace("dan_any.transformer.", "dan_any.adapter.");
      const batch = await this.importBatch(input, adapterId, {
        adapters: options.adapters,
        codecHint: options.detectOptions?.codecHint,
        filename: options.detectOptions?.filename,
        disableRecordStream: true,
      } as ImportOptionsInit);
      // 真正导出：调用目标 transformer 组件（与 exportBatch 同一路径）。
      // transformer 未注册时保留 batch 并返回空 bytes（兼容只关注 import 结果的调用方）。
      let bytes = new Uint8Array(0);
      try {
        bytes = this.exportBatch(batch, options.to, options.adapters);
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
        create(RequestSchema, { op: Op.VALIDATE, batch: batchBytes(batch) }),
      );
      return statusOf(transport.process(request)).errors;
    },
    plugin(pluginId, method, config, batch, options) {
      // 真实增量进度：直接向插件模块注入回调（与计算同一模块实例）。
      if (options?.onProgress) {
        pluginModules.get(pluginId)?.set_progress_callback?.((processed, total) => {
          options.onProgress!({ processed, total, ratio: total > 0 ? processed / total : undefined });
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
        create(RequestSchema, {
          op: Op.COMPONENT_CALL,
          componentId: pluginId,
          componentPayload: pluginRequest,
        }),
      );
      const resp = statusOf(transport.process(request));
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
      return pluginResponse;
    },
    createStream(adapterId: string, options?: StreamOptionsInit): DanAnyStream {
      const registrations = (options?.adapters ?? []).map(buildRegistration);
      const createdAtMs = options?.createdAtMs ?? 0n;
      const request = toBinary(
        RequestSchema,
        create(RequestSchema, {
          op: Op.STREAM_OPEN,
          adapterRegistrations: registrations,
          createdAtMs,
          streamConfig: create(StreamConfigSchema, {
            adapterId,
            sourceFilename: options?.filename,
            codec: options?.codec ? CODEC_MAP[options.codec] : undefined,
            chunkSize: options?.chunkSize ?? 0,
            seenStrict: options?.seenStrict ?? [],
            seenContent: options?.seenContent ?? [],
            jobIndex: options?.jobIndex ?? 0,
            disableRecordStream: options?.disableRecordStream ?? false,
            totalBytes: BigInt(Math.trunc(options?.totalBytes ?? 0)),
            processorPluginId: options?.processor?.pluginId ?? "",
            processorMethod: options?.processor?.method ?? "",
            processorConfig: options?.processor?.config ?? new Uint8Array(0),
          }),
        }),
      );
      const handle = statusOf(transport.process(request)).streamHandle!;
      let localRead = 0n;
      let closed = false;
      const call = (init: Partial<Parameters<typeof create<typeof RequestSchema>>[1]>): ReturnType<typeof statusOf> => {
        const req = toBinary(RequestSchema, create(RequestSchema, {
          streamHandle: handle,
          adapterRegistrations: registrations,
          createdAtMs,
          ...init,
        }));
        return statusOf(transport.process(req));
      };
      // SQLite 有界路径：宿主字节存储组件（MoonBit 按需范围读，不驻留整库）。
      if (options?.byteStore) {
        const store = options.byteStore;
        const storeId = `dan-any:store:${handle}`;
        transport.registerComponent(storeId, (raw) => {
          // 兼容两种 ABI 帧：裸 payload，或 u32_be(id_len)+id+payload 包装。
          let payload = raw;
          if (raw.length >= 4) {
            const idLen = new DataView(raw.buffer, raw.byteOffset, raw.byteLength).getUint32(0, false);
            if (idLen > 0 && idLen < 256 && 4 + idLen <= raw.length &&
                new TextDecoder().decode(raw.subarray(4, 4 + idLen)) === storeId) {
              payload = raw.subarray(4 + idLen);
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
        call({ op: Op.STREAM_SET_STORE, streamStoreComponentId: storeId });
      }
      return {
        handle,
        push(chunk: Uint8Array) {
          if (closed) throw new Error("dan-any stream 已关闭");
          if (!options?.onProgress && !options?.byteStore) {
            call({ op: Op.STREAM_PUSH, streamChunk: chunk });
            return;
          }
          let read = Number(localRead);
          const total = options?.totalBytes ?? 0;
          if (options?.byteStore) {
            options.byteStore.push(chunk);
            read += chunk.length;
          } else {
            const resp = call({ op: Op.STREAM_PUSH, streamChunk: chunk });
            read = Number(resp.progressRead ?? read);
          }
          localRead = BigInt(read);
          if (options?.onProgress) {
            options.onProgress({ readBytes: read, totalBytes: total, ratio: total > 0 ? read / total : undefined });
          }
        },
        finish(): number {
          if (closed) throw new Error("dan-any stream 已关闭");
          const resp = call({ op: Op.STREAM_FINISH });
          return resp.streamRecordCount ?? 0;
        },
        pull(maxBytes = 0): Uint8Array {
          if (closed) throw new Error("dan-any stream 已关闭");
          // 默认拉走全部输出帧（多次 PULL 直到空），与 core pull(0) 的语义一致。
          const chunks: Uint8Array[] = [];
          if (maxBytes > 0) {
            return call({ op: Op.STREAM_PULL, streamMaxBytes: maxBytes }).exportedBytes ?? new Uint8Array(0);
          }
          while (true) {
            const part = call({ op: Op.STREAM_PULL, streamMaxBytes: 0 }).exportedBytes;
            if (!part || part.length === 0) break;
            chunks.push(part);
          }
          const total = chunks.reduce((n, c) => n + c.length, 0);
          const out = new Uint8Array(total);
          let off = 0;
          for (const c of chunks) { out.set(c, off); off += c.length; }
          return out;
        },
        close() {
          if (closed) return;
          closed = true;
          if (options?.byteStore) options.byteStore.close?.();
          call({ op: Op.STREAM_CLOSE });
        },
      };
    },
    registerAdapterComponent(id, handler) {
      transport.registerComponent(id, handler);
    },
    registerComponentModule(id, component) {
      // ABI 帧：u32_be(id_len) + id + input。detect/import/export 共用此帧，
      // 但 payload 里没有 op 标记，旧实现"import 优先"会把 detect/export 误分发。
      // 这里按 role 注册到互不冲突的 key，彻底消除误分发。
      const unframe = (payload: Uint8Array): Uint8Array => {
        const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
        const idLen = view.getUint32(0, false);
        return payload.subarray(4 + idLen);
      };
      const importId = id;
      const detectId = `${id}:detect`;
      const transformerId = id.startsWith("dan_any.adapter.")
        ? `dan_any.transformer.${id.slice("dan_any.adapter.".length)}`
        : `dan_any.transformer.${id}`;

      if (component.component_import) {
        transport.registerComponent(importId, (payload) => component.component_import!(unframe(payload)));
      }
      if (component.component_detect) {
        transport.registerComponent(detectId, (payload) => {
          const hit = component.component_detect!(unframe(payload));
          return new Uint8Array([hit ? 1 : 0]);
        });
      }
      if (component.component_export) {
        exportModules.set(transformerId, component);
        transport.registerComponent(transformerId, (payload) => component.component_export!(unframe(payload)));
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
      const request = toBinary(RequestSchema, create(RequestSchema, {
        op: Op.ENV_SET,
        envEntries: entries.map(encodeEnvEntry),
      }));
      for (const t of transportList) {
        const resp = statusOf(t.process(request));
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

/** 帧流（varint length + DanmakuRecord protobuf）→ ImportBatch。 */
function decodeFramesToBatch(frames: Uint8Array): ImportBatch {
  const batch = create(ImportBatchSchema, {});
  let pos = 0;
  while (pos < frames.length) {
    let length = 0, shift = 0, p = pos;
    while (p < frames.length) {
      const b = frames[p++];
      length |= (b & 0x7f) << shift;
      if (b < 0x80) break;
      shift += 7;
      if (shift > 35) break;
    }
    if (p + length > frames.length) break;
    const record = fromBinary(
      // @ts-ignore 动态引入避免循环依赖
      DanmakuRecordSchema,
      frames.subarray(p, p + length),
    );
    batch.records.push(record);
    pos = p + length;
  }
  return batch;
}
