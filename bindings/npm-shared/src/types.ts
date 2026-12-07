// dan-any npm 公共类型。JS 与 WASM 两个包共用；除初始化外 API 完全一致。

import type { ImportBatch } from "./gen/dan_any/v3/bundle_pb.js";
import type { PluginResponse } from "./gen/dan_any/v3/plugin_pb.js";
import type { DetectResult } from "./gen/dan_any/parser/v1/parser_pb.js";
import type { ConvertResult } from "./gen/dan_any/abi/v1/abi_pb.js";
import type { ProgressState } from "./gen/dan_any/abi/v1/progress_pb.js";

/** 可作为输入的二进制来源。File 会附带文件名用于格式识别收窄。 */
export type BinaryInput =
  | string
  | Uint8Array
  | ArrayBuffer
  | ArrayBufferView
  | File
  | Blob
  | Record<string, unknown>;

/** 适配器选择：auto / 平台内 / 组内 / 显式 adapter id。 */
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
  /** 宿主注入的 adapter 描述；detect/importBatch 提供时走注册表 + 统一解析器。 */
  adapters?: AdapterRegistrationInit[];
  /**
   * 检测进度：processed = 已测试的适配器数，total = 本次会尝试的适配器数，
   * state.componentId = 当前正在测试的适配器 id。命中即停，processed 可能小于 total。
   */
  onProgress?: (p: { processed: number; total: number; state?: ProgressState }) => void;
}

export interface ImportOptionsInit extends Omit<DetectOptionsInit, "onProgress"> {
  /** 输入总字节数（未知时省略）；进度按输入字节口径。 */
  totalBytes?: number;
  /** 每块输入后回调（输入字节口径），带统一进度快照。 */
  onProgress?: (p: { readBytes: number; totalBytes: number; ratio?: number; state?: ProgressState }) => void;
  /** 分块喂入大小（默认 64 KiB）；每块返回后宿主可刷新 UI。 */
  chunkSize?: number;
  /** 确定性 ID 命名空间。 */
  jobIndex?: number;
  /** 确定性 ID 时间种子。 */
  createdAtMs?: bigint;
  /** record ID 生成种子（u64）；缺省由输入字节 SHA-256 派生。与 createdAtMs 无关。 */
  seed?: bigint;
  /** 源输入附件策略：默认 none，不把输入复制进 batch。 */
  attachment?: "none" | "original" | "normalized";
  /** finish 后显式执行 import_dedupe（默认关）。 */
  dedupe?: boolean;
}

export interface ConvertOptionsInit {
  from?: AdapterSelection;
  to: string;
  detectOptions?: DetectOptionsInit;
  /** 宿主显式注入的 adapter 描述；主入口不内置任何 adapter。 */
  adapters?: AdapterRegistrationInit[];
  createdAtMs?: bigint;
  /** 宿主字节存储：SQLite 有界流式路径。push 的块由此存储持有，MoonBit 只按需读页。 */
  byteStore?: ByteStore;
  /** 输入总字节数（未知时省略）；进度按输入字节口径。 */
  totalBytes?: number;
  /** 每块输入后回调；readBytes/totalBytes 单位字节，totalBytes=0 表示未知。 */
  onProgress?: (p: { readBytes: number; totalBytes: number; ratio?: number; state?: ProgressState }) => void;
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
  formatVersion?: string;
  source?: string;
  canDetect?: boolean;
  canImport?: boolean;
  canExport?: boolean;
}

/** 组件：帧解包后的回调（payload 为 u32_be(id_len)+id+u64_be(seed)+input）。 */
export type ComponentHandler = (payload: Uint8Array) => Uint8Array | undefined;

export interface ComponentModule {
  component_info?: () => Uint8Array;
  component_detect?: (bytes: Uint8Array) => number;
  component_import?: (bytes: Uint8Array, seed?: bigint) => Uint8Array;
  component_export?: (bytes: Uint8Array) => Uint8Array;
  /** 插件统一入口：接收 PluginRequest 二进制，返回 PluginResponse 二进制。 */
  component_call?: (bytes: Uint8Array) => Uint8Array;
  /** 真实增量进度回调（插件/transformer 模块导出 setProgressCallback 时提供）。 */
  set_progress_callback?: (cb: (processed: number, total: number) => void) => void;
  /** 统一进度快照（ProgressState protobuf 字节）；JS 包子路径是独立模块实例，需要向它取。 */
  progress_snapshot?: () => Uint8Array;
}

/** 宿主注入的环境变量条目。 */
export interface EnvEntryInit { key: string; value: string | Uint8Array }

/** 客户端构造选项：自动采集宿主时区；env 可显式覆盖或补充（如 TZif 字节）。 */
export interface EnvOptionsInit { env?: EnvEntryInit[]; autoEnv?: boolean }

/** 插件调用：config / batch 必须是按插件 schema 编码的 protobuf 二进制。 */
export type PluginBytes = Uint8Array;

/** FRAMES 导入会话配置（对应 ABI OP_IMPORT_OPEN，output=FRAMES）。 */
export interface StreamOptionsInit {
  /** 文件名提示：参与 codec / 格式识别收窄。 */
  filename?: string;
  codec?: "unknown" | "none" | "gzip" | "zlib" | "deflate" | "brotli";
  chunkSize?: number;
  /** 外部已持久化的去重键（跨批次过滤）。 */
  seenStrict?: string[];
  seenContent?: string[];
  jobIndex?: number;
  /** 宿主注册的 adapter 描述；finish 阶段需要。 */
  adapters?: AdapterRegistrationInit[];
  createdAtMs?: bigint;
  /**
   * record ID 生成种子（u64），与 createdAtMs 无关。
   * 流式会话在 OPEN 时就要确定种子，此时还拿不到全部字节，故不自动派生：缺省 0。
   */
  seed?: bigint;
  /** 禁用逐条流式路径（非标准组件/测试 mock 使用）。 */
  disableRecordStream?: boolean;
  /** 宿主字节存储：SQLite 有界路径。 */
  byteStore?: ByteStore;
  /** 输入总字节数；进度上报用。 */
  totalBytes?: number;
  /** 每块输入后回调（输入字节口径），带统一进度快照。 */
  onProgress?: (p: { readBytes: number; totalBytes: number; ratio?: number; state?: ProgressState }) => void;
  /**
   * 可选流式处理器：每次 PUSH/FINISH 解析出的记录组成一批交给该插件处理，
   * 插件输出替换该批帧。不传则不启用，流行为与未引入该特性前一致。
   * `config` 为插件专有 Config 的 protobuf 编码（如 DetaoluConfig）。
   * 注意：byteStore（SQLite 有界路径）下 `push` 不发送 IMPORT_PUSH，处理器只在
   * FINISH 处理整批；CLI 的 output_sink 直出路径不支持处理器。
   */
  processor?: StreamProcessorInit;
}

export interface StreamProcessorInit {
  /** 插件 id，如 `dan_any.plugin.detaolu`。 */
  pluginId: string;
  /** 插件 method；缺省 `run`。 */
  method?: string;
  /** 插件 Config 的 protobuf 字节。 */
  config: Uint8Array;
}

/** 流式会话：OPEN → PUSH* → FINISH → PULL* → CLOSE。 */
export interface DanAnyStream {
  readonly handle: number;
  /** 喂一块输入；可在任意字节边界切分。 */
  push(chunk: Uint8Array): void;
  /** 结束输入并执行解析 + 去重；返回去重后记录数。 */
  finish(): number;
  /** 拉取输出帧流（length-delimited protobuf DanmakuRecord）；maxBytes<=0 拉全部。 */
  pull(maxBytes?: number): Uint8Array;
  close(): void;
}

/** 字节级 ImportBatch 摘要（OP_BATCH_SUMMARY 结果）。 */
export interface BatchSummary {
  /** 输入字节数。 */
  bytes: number;
  records: number;
  origins: number;
  /** origin_links 条数。 */
  links: number;
  attachments: number;
  weightSignals: number;
  relations: number;
  mergeGroups: number;
  hasPreservation: boolean;
  hasDedupeReport: boolean;
  /** 仅 include:["position"] 时存在。 */
  minPositionMs?: number;
  maxPositionMs?: number;
  /** 仅 include:["position"] 时统计；否则为 0。 */
  recordsWithoutPosition: number;
  /** 仅 include:["advanced"] 时扫描；content.native（神弹幕）记录数。 */
  advancedRecords: number;
  /** 仅 include:["authors"] 时扫描；有 author.id 的记录数。 */
  recordsWithAuthor: number;
  /** 仅 include:["authors"] 时扫描；不同 (domain,id) 作者数。 */
  distinctAuthors: number;
}

/**
 * batchSummary 可选扫描项；默认不传只做顶层计数。
 * `"position"` 才计算 minPositionMs/maxPositionMs 与 recordsWithoutPosition。
 */
export type BatchSummaryInclude = "position" | "advanced" | "authors";

/**
 * 字节级字段投影：每个 mask 为空表示该层全部保留（含未知字段）；
 * 非空时只保留列出的 protobuf 字段号，值字节原样拷贝。
 */
export interface BatchProjectionInit {
  /** ImportBatch 顶层字段号 1..9。 */
  topLevelFields?: number[];
  /** DanmakuRecord 顶层字段号。 */
  recordFields?: number[];
  /** OriginRecord 顶层字段号。 */
  originFields?: number[];
  /** OriginLink 顶层字段号（1=record_id, 2=origins）。 */
  linkFields?: number[];
}


/** 分片步长：数字 = 固定单位/片；"auto"（缺省）= 按总量自动放大。 */
export type ProgressStepUnits = number | "auto";

export interface DanAnyClient {
  abiVersion(): number;
  /** 底层 ABI：Request 二进制 → Response 二进制。 */
  process(request: Uint8Array): Uint8Array;
  /**
   * 统一进度快照：正在运行什么、处在哪个阶段、已处理/总数。
   * 没有观测到快照时发一次 OP_PROGRESS_QUERY；从未运行过返回 undefined。
   */
  progress(): ProgressState | undefined;
  /** 监听统一进度（WASM 下按 ABI 响应/分片触发，不是执行中回调）。返回取消函数。 */
  onProgress(cb: (state: ProgressState) => void): () => void;
  detect(input: BinaryInput, options?: DetectOptionsInit): Promise<DetectResult>;
  import(input: BinaryInput, adapterId: string, options?: ImportOptionsInit): Promise<ImportBatch>;
  /** 导入：返回 ImportBatch protobuf 字节，不在客户端解码成对象。 */
  importBytes(input: BinaryInput, adapterId: string, options?: ImportOptionsInit): Promise<Uint8Array>;
  /** 字节级摘要：只扫描 wire，不解码成对象。 */
  batchSummary(batch: ImportBatch | Uint8Array, options?: { include?: BatchSummaryInclude[] }): BatchSummary;
  /** 字节级投影：按字段号保留，值字节原样拷贝。 */
  projectBatch(batch: ImportBatch | Uint8Array, projection: BatchProjectionInit): Uint8Array;
  /**
   * 合并多个 ImportBatch（按输入顺序拼接）。record id 冲突（同 id 不同 digest）报错；
   * `dedupe` 为 true 时合并后再执行一次 import_dedupe。
   */
  merge(batches: (ImportBatch | Uint8Array)[], options?: {
    dedupe?: boolean;
    /** 每片合并多少个输入批次；缺省/auto 按批次数自动放大。 */
    progressStepUnits?: ProgressStepUnits;
    /** 合并进度：processed/total 以输入批次为单位，每片响应后触发。 */
    onProgress?: (p: { processed: number; total: number; state?: ProgressState }) => void;
  }): ImportBatch;
  /** 字节级分片；默认 recordsOnly（每片只含 records），fullMetadata 保留引用元数据。 */
  splitBatch(batch: ImportBatch | Uint8Array, options: {
    recordsPerChunk: number;
    mode?: "recordsOnly" | "fullMetadata";
  }): Uint8Array[];
  /** 同 merge，但返回 ImportBatch 字节，不在客户端解码。 */
  mergeBytes(batches: (ImportBatch | Uint8Array)[], options?: {
    dedupe?: boolean;
    progressStepUnits?: ProgressStepUnits;
    onProgress?: (p: { processed: number; total: number; state?: ProgressState }) => void;
  }): Uint8Array;
  export(batch: ImportBatch | Uint8Array, adapterId: string, adapters?: AdapterRegistrationInit[], options?: {
    onProgress?: (p: { processed: number; total: number; state?: ProgressState }) => void;
    /** 每片多少条记录；缺省/auto 按记录数自动放大。 */
    progressStepUnits?: ProgressStepUnits;
  }): Uint8Array;
  convert(input: BinaryInput, options: ConvertOptionsInit): Promise<ConvertResult>;
  validate(batch: ImportBatch | Uint8Array): string[];
  /** 调用插件：经 OP_COMPONENT_CALL 转发到已注册的插件组件；返回解出的 PluginResponse。 */
  plugin(
    pluginId: string,
    method: string,
    config: PluginBytes,
    batch: PluginBytes,
    options?: {
      createdAtMs?: bigint;
      onProgress?: (p: { processed: number; total: number; ratio?: number; state?: ProgressState }) => void;
      /** 每片多少条记录；缺省/auto 按记录数自动放大。 */
      progressStepUnits?: ProgressStepUnits;
    },
  ): PluginResponse;
  registerAdapterComponent(id: string, handler: ComponentHandler): void;
  /**
   * 注册适配器组件模块。按 role 自动分出三个独立 handler：
   * - import → `id`
   * - detect → `${id}:detect`（需 component_detect）
   * - export → transformer id（由 adapter id 推导，需 component_export）
   *
   * 返回可直接放入 `options.adapters` / `exportBatch(..., adapters)` 的注册元数据，
   * 其 `detectComponentId` / `exportComponentId` 已指向上述 key；`platform` / `carrier`
   * 从 `component_info()` 解析，调用方可按需覆盖。
   */
  registerComponentModule(id: string, component: ComponentModule): AdapterRegistrationInit;
  /** 注册插件组件（component_call 收到已解包的 PluginRequest 二进制）。 */
  registerPluginModule(id: string, module: ComponentModule): void;
  /** 创建流式会话（会话式 ABI）。 */
  createStream(adapterId: string, options?: StreamOptionsInit): DanAnyStream;
  /** 设置注入到 MoonBit 的环境变量；同 key 覆盖。 */
  setEnv(entries: EnvEntryInit[]): void;
}
