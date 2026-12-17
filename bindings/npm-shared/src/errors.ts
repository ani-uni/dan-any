// 结构化错误：ABI / 插件状态码 + 阶段与上下文。JS 与 WASM 两个包共用。

import type { AbiStatus } from "./gen/dan_any/abi/v1/abi_pb.js";
import type { PluginStatus } from "./gen/dan_any/v3/plugin_pb.js";

export type DanAnyErrorCode =
  | AbiStatus
  | PluginStatus
  | "INVALID_INPUT"
  | "UNSUPPORTED"
  | "NOT_REGISTERED";

export interface DanAnyErrorOptions {
  phase?: string;
  details?: unknown;
  cause?: unknown;
}

export class DanAnyError extends Error {
  readonly code: DanAnyErrorCode;
  readonly phase?: string;
  readonly details?: unknown;

  constructor(message: string, code: DanAnyErrorCode, options: DanAnyErrorOptions = {}) {
    super(message);
    this.name = "DanAnyError";
    this.code = code;
    this.phase = options.phase;
    this.details = options.details;
    if (options.cause !== undefined) {
      try {
        (this as Error & { cause?: unknown }).cause = options.cause;
      } catch {
        /* cause 只读时不覆盖 */
      }
    }
  }
}
