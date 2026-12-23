// dan-any npm 公共类型。JS 与 WASM 两个包共用；除初始化外 API 完全一致。

import type { DanmakuBundle } from "./gen/dan_any/v3/bundle_pb.js";
import type { PluginResponse } from "./gen/dan_any/v3/plugin_pb.js";
import type { DetectResult } from "./gen/dan_any/parser/v1/parser_pb.js";
import type { ProgressState } from "./gen/dan_any/v3/progress_pb.js";

/** 可作为输入的原生二进制来源；普通对象不接受，避免静默 JSON.stringify。 */
import type {
  BundleRecordInput,
  CreateBundleFromRecordsOptions,
} from "./bundle-records.js";
export type { BundleRecordInput, CreateBundleFromRecordsOptions };

export type BinaryInput =
  | string
  | Uint8Array
  | ArrayBuffer
  | ArrayBufferView
  | File
  | Blob;

/** 适配器选择：auto / 平台内 / 组内 / 显式 adapter id（slug 或全 id 均可）。 */
export type AdapterSelection =
  | "auto"
  | { platform: string }
  | { group: string[] }
  | { adapter: string }
  | string;

export interface DetectOptionsInit {
  platformHint?: string;
  adapterId?: string;
  codecHint?: "unknown" | "none" | "gzip" | "zlib" | "deflate" | "brotli";
  filename?: string;
  url?: string;
  contentType?: string;
  contentEncoding?: string;
  allowSlow?: boolean;
  /** 适配器注册子集；省略时用 client 已注册的全部。 */
  adapters?: AdapterRegistrationInit[];
  onProgress?: (p: { processed: number; total: number; state?: ProgressState }) => void;
}

export interface ImportOptionsInit extends Omit<DetectOptionsInit, "onProgress"> {
  totalBytes?: number;
  onProgress?: (p: { readBytes: number; totalBytes: number; ratio?: number; state?: ProgressState }) => void;
  progressStepUnits?: ProgressStepUnits;
  chunkSize?: number;
  jobIndex?: number;
  createdAtMs?: bigint;
  /** record ID 生成种子（u64）；缺省由输入字节 SHA-256 派生。与 createdAtMs 无关。 */
  seed?: bigint;
  attachment?: "none" | "original" | "normalized";
  dedupe?: boolean;
  /** 适配器可选配置载荷（按适配器 proto 编码的二进制）。 */
  config?: Uint8Array;
}

export interface ConvertOptionsInit {
  /** 输入适配器选择；默认 "auto"（detect）。 */
  from?: AdapterSelection;
  to: string;
  detectOptions?: DetectOptionsInit;
  adapters?: AdapterRegistrationInit[];
  createdAtMs?: bigint;
  seed?: bigint;
  byteStore?: ByteStore;
  totalBytes?: number;
  onProgress?: (p: { readBytes: number; totalBytes: number; ratio?: number; state?: ProgressState }) => void;
  progressStepUnits?: ProgressStepUnits;
  /** 输入适配器可选配置载荷。 */
  importConfig?: Uint8Array;
  /** 输出导出器可选配置载荷（如 AssOptions 编码字节）。 */
  exportConfig?: Uint8Array;
}

/** 宿主字节存储：把流式的块拼成可按范围读取的数据。 */
export interface ByteStore {
  push(chunk: Uint8Array): void;
  byteLength(): number;
  readRange(offset: number, length: number): Uint8Array;
  close?(): void;
}

export interface AdapterRegistrationInit {
  id: string;
  componentId?: string;
  detectComponentId?: string;
  exportComponentId?: string;
  version?: string;
  platform: string;
  carrier: string;
  extensions?: string[];
  mimes?: string[];
  formatVersion?: string;
  source?: string;
  canDetect?: boolean;
  canImport?: boolean;
  canExport?: boolean;
}

/** 组件回调：直接收到 (payload, seed, config)，无二进制分帧。 */
export type ComponentHandler = (
  payload: Uint8Array,
  seed: bigint,
  config?: Uint8Array,
) => Uint8Array | undefined;

export interface ComponentModule {
  component_info?: () => Uint8Array;
  component_detect?: (bytes: Uint8Array) => number;
  component_import?: (bytes: Uint8Array, seed?: bigint, config?: Uint8Array) => Uint8Array;
  component_export?: (bytes: Uint8Array, config?: Uint8Array) => Uint8Array;
  /** 统一插件入口：收到 PluginRequest 二进制，返回 PluginResponse 二进制。 */
  component_call?: (bytes: Uint8Array) => Uint8Array;
  component_call_job?: (bytes: Uint8Array) => Uint8Array;
  component_call_step?: (budget: number) => Uint8Array;
  component_call_abort?: () => void;
  component_export_job?: (bytes: Uint8Array, config?: Uint8Array) => Uint8Array;
  component_export_step?: (budget: number) => Uint8Array;
  component_export_abort?: () => void;
  /** 适配器导出的 native 降级函数（NativeDowngradeCallRequest -> NativeDowngradeCallResponse）。 */
  component_downgrade?: (bytes: Uint8Array) => Uint8Array;
  /** 适配器导出的降级平台名（UTF-8 字节）。 */
  component_downgrade_platform?: () => Uint8Array;
  /** 总打包降级表（adapters/all 导出）：platform -> (input) => response。 */
  component_downgrades?: Record<string, (bytes: Uint8Array) => Uint8Array>;
  /** 降级插件接收依赖注入回调（函数式通道）与无全局状态 per-client 调用。 */
  register_downgrade?: (platform: string, handler: (bytes: Uint8Array) => Uint8Array) => void;
  clear_downgrades?: () => void;
  component_call_with_lookup?: (
    bytes: Uint8Array,
    handlers: ReadonlyMap<string, (bytes: Uint8Array) => Uint8Array>,
  ) => Uint8Array;
  /** 适配器导出的平台默认权重公式与点赞计数字段（PlatformWeightSpec 编码字节）。 */
  component_weight_formula?: () => Uint8Array;
  /** 适配器导出的权重公式平台名（UTF-8 字节）。 */
  component_weight_formula_platform?: () => Uint8Array;
  /** 总打包权重公式表（adapters/all 导出）：platform -> PlatformWeightSpec 字节（或惰性函数）。 */
  component_weight_formulas?: Record<string, Uint8Array | (() => Uint8Array)>;
  /** 权重公式插件接收依赖注入（函数式通道）与无全局状态 per-client 调用。 */
  register_weight_formula?: (profileBytes: Uint8Array) => void;
  clear_weight_formulas?: () => void;
  component_call_with_profiles?: (
    bytes: Uint8Array,
    profiles: ReadonlyMap<string, Uint8Array>,
  ) => Uint8Array;
  set_progress_callback?: (cb: (processed: number, total: number) => void) => void;
  progress_snapshot?: () => Uint8Array;
}

/** 可作为 client.use() 的模块集合。 */
export type UseModule =
  | ComponentModule
  | ComponentModule[]
  | { id: string; component: ComponentModule }
  | { id: string; component: ComponentModule }[];

/** 宿主注入的环境变量条目。 */
export interface EnvEntryInit { key: string; value: string | Uint8Array }

export interface EnvOptionsInit {
  env?: EnvEntryInit[];
  autoEnv?: boolean;
  /** WASM full 包专用：预注入全部内置适配器注册信息（默认 true）。 */
  builtinAdapters?: AdapterRegistrationInit[];
}

export type PluginBytes = Uint8Array;

/** FRAMES 流式导入会话配置（对应 StreamOpen / StreamImportConfig）。 */
export interface StreamOptionsInit {
  filename?: string;
  codec?: "unknown" | "none" | "gzip" | "zlib" | "deflate" | "brotli";
  chunkSize?: number;
  seenStrict?: string[];
  seenContent?: string[];
  jobIndex?: number;
  adapters?: AdapterRegistrationInit[];
  createdAtMs?: bigint;
  seed?: bigint;
  disableStreamDedupe?: boolean;
  disableRecordStream?: boolean;
  byteStore?: ByteStore;
  totalBytes?: number;
  onProgress?: (p: { readBytes: number; totalBytes: number; ratio?: number; state?: ProgressState }) => void;
  processor?: StreamProcessorInit;
}

export interface StreamProcessorInit {
  pluginId: string;
  method?: string;
  config: Uint8Array;
}

/** FRAMES 流式会话：StreamOpen → Push* → Finish → Pull* → Close。 */
export interface DanAnyStream {
  readonly handle: number;
  push(chunk: Uint8Array): void;
  finish(): number;
  pull(maxBytes?: number): Uint8Array;
  close(): void;
}

/** 字节级 DanmakuBundle 摘要。 */
export interface BatchSummary {
  bytes: number;
  records: number;
  origins: number;
  links: number;
  attachments: number;
  weightSignals: number;
  relations: number;
  mergeGroups: number;
  hasPreservation: boolean;
  hasDedupeReport: boolean;
  minPositionMs?: number;
  maxPositionMs?: number;
  recordsWithoutPosition: number;
  advancedRecords: number;
  recordsWithAuthor: number;
  distinctAuthors: number;
}

export type BatchSummaryInclude = "position" | "advanced" | "authors";

export interface BatchProjectionInit {
  topLevelFields?: number[];
  recordFields?: number[];
  originFields?: number[];
  linkFields?: number[];
}

export type ProgressStepUnits = number | "auto";

/** 转换结果：bundle 为解码后的 DanmakuBundle，bytes 为目标格式输出。 */
export interface ConvertResult {
  bundle: DanmakuBundle;
  bytes: Uint8Array;
  inputAdapterId: string;
  inputFormat: string;
  outputAdapterId: string;
  outputFormat: string;
}

export interface DanAnyClient {
  abiVersion(): number;
  process(request: Uint8Array): Uint8Array;
  progress(): ProgressState | undefined;
  onProgress(cb: (state: ProgressState) => void): () => void;
  detect(input: BinaryInput, options?: DetectOptionsInit): Promise<DetectResult>;
  import(input: BinaryInput, adapterId: string, options?: ImportOptionsInit): Promise<DanmakuBundle>;
  importBytes(input: BinaryInput, adapterId: string, options?: ImportOptionsInit): Promise<Uint8Array>;
  /** 直接从普通记录数组构造带规范 OriginMeta 与 SHA-256 content_digest 的 DanmakuBundle。 */
  importRecords(
    records: readonly BundleRecordInput[],
    options?: CreateBundleFromRecordsOptions,
  ): DanmakuBundle;
  /** 直接从普通记录数组构造序列化 DanmakuBundle 字节（零 JSON 往返）。 */
  importRecordsBytes(
    records: readonly BundleRecordInput[],
    options?: CreateBundleFromRecordsOptions,
  ): Uint8Array;
  batchSummary(bundle: DanmakuBundle | Uint8Array, options?: { include?: BatchSummaryInclude[] }): BatchSummary;
  projectBatch(bundle: DanmakuBundle | Uint8Array, projection: BatchProjectionInit): Uint8Array;
  merge(bundles: (DanmakuBundle | Uint8Array)[], options?: MergeOptions): DanmakuBundle;
  mergeBytes(bundles: (DanmakuBundle | Uint8Array)[], options?: MergeOptions): Uint8Array;
  splitBatch(bundle: DanmakuBundle | Uint8Array, options: {
    recordsPerChunk: number;
    mode?: "recordsOnly" | "fullMetadata";
  }): Uint8Array[];
  export(bundle: DanmakuBundle | Uint8Array, adapterId: string, adapters?: AdapterRegistrationInit[], options?: ExportOptions): Uint8Array;
  convert(input: BinaryInput, options: ConvertOptionsInit): Promise<ConvertResult>;
  validate(bundle: DanmakuBundle | Uint8Array): string[];
  plugin(
    pluginId: string,
    method: string,
    config: PluginBytes,
    bundle: PluginBytes,
    options?: PluginOptions,
  ): PluginResponse;
  /** 单次 ABI 穿越执行多插件管线，支持在末尾统一重算或跳过展示视图 Digest。 */
  runPipeline(
    bundle: DanmakuBundle | Uint8Array,
    steps: RunPipelineStepInit[],
    options?: RunPipelineOptions,
  ): RunPipelineResult;
  /** 一键注册：适配器模块 / 插件模块 / 数组 / { id, component }。链式和 metadata 兼顾。 */
  use(modules: UseModule): this;
  registerAdapter(idOrModule: string | ComponentModule, component?: ComponentModule): AdapterRegistrationInit;
  registerPlugin(idOrModule: string | ComponentModule, component?: ComponentModule): void;
  registerAdapterComponent(id: string, handler: ComponentHandler): void;
  registerComponentModule(id: string, component: ComponentModule): AdapterRegistrationInit;
  registerPluginModule(id: string, module: ComponentModule): void;
  createStream(adapterId: string, options?: StreamOptionsInit): DanAnyStream;
  setEnv(entries: EnvEntryInit[]): void;
}

export interface RunPipelineStepInit {
  pluginId: string;
  method: string;
  config?: PluginBytes;
}

export type RunPipelineDigestMode = "once_at_end" | "skip_for_view" | "every_step";

export interface RunPipelineOptions {
  digestMode?: RunPipelineDigestMode;
  createdAtMs?: bigint;
}

export interface PipelineStepReportResult {
  pluginId: string;
  method: string;
  report: Uint8Array;
}

export interface RunPipelineResult {
  bundle: Uint8Array;
  stepReports: PipelineStepReportResult[];
}

export interface MergeOptions {
  dedupe?: boolean;
  progressStepUnits?: ProgressStepUnits;
  onProgress?: (p: { processed: number; total: number; state?: ProgressState }) => void;
}

export interface ExportOptions {
  onProgress?: (p: { processed: number; total: number; state?: ProgressState }) => void;
  progressStepUnits?: ProgressStepUnits;
  /** 导出器可选配置载荷（如 AssOptions 编码后的 protobuf 二进制）。 */
  config?: Uint8Array;
}

export interface PluginOptions {
  createdAtMs?: bigint;
  onProgress?: (p: { processed: number; total: number; ratio?: number; state?: ProgressState }) => void;
  progressStepUnits?: ProgressStepUnits;
}
