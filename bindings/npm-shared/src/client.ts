// DanAnyClient：JS 与 WASM 共用。唯一差异是注入的 Transport（初始化时决定）。

import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  RequestSchema,
  ResponseSchema,
  Op,
  InputSelectionSchema,
  AdapterRegistrationSchema,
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

/** 创建共用 client。transport 由 JS/WASM 初始化路径注入。 */
export function createDanAnyClient(transport: Transport): DanAnyClient {
  return {
    abiVersion() {
      return transport.abiVersion();
    },
    process(request) {
      return transport.process(request);
    },
    async detect(input: BinaryInput, options?: DetectOptionsInit) {
      const { bytes, filename } = await normalizeInput(input);
      const request = toBinary(
        RequestSchema,
        create(RequestSchema, {
          op: Op.DETECT,
          inputBytes: bytes,
          detectOptions: buildDetectOptions(options, filename),
          adapterRegistrations: (options?.adapters ?? []).map(buildRegistration),
        }),
      );
      const resp = statusOf(transport.process(request));
      return fromBinary(DetectResultSchema, resp.detect!) as DetectResult;
    },
    async importBatch(input: BinaryInput, adapterId: string, options?: ImportOptionsInit) {
      const { bytes, filename } = await normalizeInput(input);
      const request = toBinary(
        RequestSchema,
        create(RequestSchema, {
          op: Op.PARSE_IMPORT,
          inputBytes: bytes,
          adapterId,
          detectOptions: buildDetectOptions(options, filename),
          adapterRegistrations: (options?.adapters ?? []).map(buildRegistration),
        }),
      );
      const resp = statusOf(transport.process(request));
      return fromBinary(ImportBatchSchema, resp.batch!);
    },
    exportBatch(batch, adapterId, adapters) {
      const request = toBinary(
        RequestSchema,
        create(RequestSchema, {
          op: Op.EXPORT,
          batch: batchBytes(batch),
          outputAdapterId: adapterId,
          adapterRegistrations: (adapters ?? []).map(buildRegistration),
        }),
      );
      const resp = statusOf(transport.process(request));
      return resp.exportedBytes!;
    },
    async convert(input: BinaryInput, options: ConvertOptionsInit) {
      const { bytes, filename } = await normalizeInput(input);
      const request = toBinary(
        RequestSchema,
        create(RequestSchema, {
          op: Op.CONVERT,
          inputBytes: bytes,
          inputSelection: buildSelection(options.from),
          outputAdapterId: options.to,
          detectOptions: buildDetectOptions(options.detectOptions, filename),
          adapterRegistrations: (options.adapters ?? []).map(buildRegistration),
          createdAtMs: options.createdAtMs,
        }),
      );
      const resp = statusOf(transport.process(request));
      return resp.convertResult! as ConvertResult;
    },
    validate(batch) {
      const request = toBinary(
        RequestSchema,
        create(RequestSchema, { op: Op.VALIDATE, batch: batchBytes(batch) }),
      );
      return statusOf(transport.process(request)).errors;
    },
    plugin(pluginId, method, config, batch, options) {
      const pluginRequest = toBinary(
        PluginRequestSchema,
        create(PluginRequestSchema, {
          pluginId,
          method,
          config: pluginPayloadBytes(config, "config"),
          batch: pluginPayloadBytes(batch, "batch"),
          createdAtMs: options?.createdAtMs ?? 0n,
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
      if (!module.component_call) {
        throw new TypeError(`dan-any: 插件模块 ${id} 缺少 component_call`);
      }
      // OP_COMPONENT_CALL 直接透传 component_payload（PluginRequest 二进制），无 id 帧前缀。
      transport.registerComponent(id, (payload) => module.component_call!(payload));
    },
  };
}
