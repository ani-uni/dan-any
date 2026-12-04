// dan-any npm 公共类型。JS 与 WASM 两个包共用；除初始化外 API 完全一致。

import type { ImportBatch } from "./gen/dan_any/v3/bundle_pb.js";
import type { PluginResponse } from "./gen/dan_any/v3/plugin_pb.js";
import type { DetectResult } from "./gen/dan_any/parser/v1/parser_pb.js";
import type { ConvertResult } from "./gen/dan_any/abi/v1/abi_pb.js";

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
}

export interface ImportOptionsInit extends DetectOptionsInit {}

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
  onProgress?: (p: { readBytes: number; totalBytes: number; ratio?: number }) => void;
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

/** 组件：帧解包后的回调（payload 为 u32_be(id_len)+id+input）。 */
export type ComponentHandler = (payload: Uint8Array) => Uint8Array | undefined;

export interface ComponentModule {
  component_info?: () => Uint8Array;
  component_detect?: (bytes: Uint8Array) => number;
  component_import?: (bytes: Uint8Array) => Uint8Array;
  component_export?: (bytes: Uint8Array) => Uint8Array;
  /** 插件统一入口：接收 PluginRequest 二进制，返回 PluginResponse 二进制。 */
  component_call?: (bytes: Uint8Array) => Uint8Array;
  /** 真实增量进度回调（插件/transformer 模块导出 setProgressCallback 时提供）。 */
  set_progress_callback?: (cb: (processed: number, total: number) => void) => void;
}

/** 宿主注入的环境变量条目。 */
export interface EnvEntryInit { key: string; value: string | Uint8Array }

/** 客户端构造选项：自动采集宿主时区；env 可显式覆盖或补充（如 TZif 字节）。 */
export interface EnvOptionsInit { env?: EnvEntryInit[]; autoEnv?: boolean }

/** 插件调用：config / batch 必须是按插件 schema 编码的 protobuf 二进制。 */
export type PluginBytes = Uint8Array;

/** 流式会话配置（对应 ABI OP_STREAM_OPEN 的 StreamConfig）。 */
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
  /** 禁用逐条流式路径（非标准组件/测试 mock 使用）。 */
  disableRecordStream?: boolean;
  /** 宿主字节存储：SQLite 有界路径。 */
  byteStore?: ByteStore;
  /** 输入总字节数；进度上报用。 */
  totalBytes?: number;
  /** 每块输入后回调（输入字节口径）。 */
  onProgress?: (p: { readBytes: number; totalBytes: number; ratio?: number }) => void;
  /**
   * 可选流式处理器：每次 PUSH/FINISH 解析出的记录组成一批交给该插件处理，
   * 插件输出替换该批帧。不传则不启用，流行为与未引入该特性前一致。
   * `config` 为插件专有 Config 的 protobuf 编码（如 DetaoluConfig）。
   * 注意：byteStore（SQLite 有界路径）下 `push` 不发送 STREAM_PUSH，处理器只在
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

export interface DanAnyClient {
  abiVersion(): number;
  /** 底层 ABI：Request 二进制 → Response 二进制。 */
  process(request: Uint8Array): Uint8Array;
  detect(input: BinaryInput, options?: DetectOptionsInit): Promise<DetectResult>;
  importBatch(input: BinaryInput, adapterId: string, options?: ImportOptionsInit): Promise<ImportBatch>;
  exportBatch(batch: ImportBatch | Uint8Array, adapterId: string, adapters?: AdapterRegistrationInit[], options?: { onProgress?: (p: { processed: number; total: number }) => void }): Uint8Array;
  convert(input: BinaryInput, options: ConvertOptionsInit): Promise<ConvertResult>;
  validate(batch: ImportBatch | Uint8Array): string[];
  /** 调用插件：经 OP_COMPONENT_CALL 转发到已注册的插件组件；返回解出的 PluginResponse。 */
  plugin(
    pluginId: string,
    method: string,
    config: PluginBytes,
    batch: PluginBytes,
    options?: { createdAtMs?: bigint; onProgress?: (p: { processed: number; total: number; ratio?: number }) => void },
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
