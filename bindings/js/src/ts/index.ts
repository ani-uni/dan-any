// @dan-uni/dan-any (JS)：直接加载 MoonBit JS 产物，无初始化步骤。

import * as moonbit from "../../moonbit-dist/api.js";
import { createDanAnyClient, type Transport } from "../../../npm-shared/src/client.js";
import type {
  ComponentHandler,
  DanAnyClient,
  EnvOptionsInit,
} from "../../../npm-shared/src/types.js";

const transport: Transport = {
  abiVersion: () => moonbit.dan_any_js_abi_version() as number,
  process: (request) => moonbit.dan_any_js_process(request) as Uint8Array,
  registerComponent: (id, handler: ComponentHandler) => {
    moonbit.dan_any_register_component(id, handler as never);
  },
};

/** 创建 JS 版 client（同步，无需 await）。 */
export function createClient(options?: EnvOptionsInit): DanAnyClient {
  return createDanAnyClient(transport, options);
}

/** 默认 client（JS 版无异步初始化，直接可用）。 */
export const danAny: DanAnyClient = createClient();

/** 已完成的 Promise：与 WASM 包的 ready 用法一致（await ready 在两边都能跑）。 */
export { ready } from "../../../npm-shared/src/ready.js";

export { createDanAnyClient, type Transport } from "../../../npm-shared/src/client.js";
export type {
  BinaryInput,
  AdapterSelection,
  DetectOptionsInit,
  ImportOptionsInit,
  ConvertOptionsInit,
  AdapterRegistrationInit,
  BatchSummary,
  BatchProjectionInit,
  ProgressStepUnits,
  ComponentHandler,
  ComponentModule,
  DanAnyClient,
  EnvEntryInit,
  EnvOptionsInit,
} from "../../../npm-shared/src/types.js";
export { normalizeInput, normalizeInputSync } from "../../../npm-shared/src/io.js";
export { create, toBinary, fromBinary, createRegistry, type Message } from "@bufbuild/protobuf";
// protobuf 消息 schema（供高级用法）
export * from "../../../npm-shared/src/gen/dan_any/abi/v1/abi_pb.js";
export * as v3 from "../../../npm-shared/src/gen/dan_any/v3/bundle_pb.js";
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
