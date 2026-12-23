// Cross-runtime capability detection & backend selection helpers (neutral ESM: browser / Workers / Node / Deno / Bun).

export type WasmCapability = "wasm-gc" | "wasm-linear" | "none";
export type HostTier = "constrained" | "balanced" | "high";
export type RuntimeKind = "workers" | "edge" | "browser" | "node";

export interface RuntimeProfile {
  readonly tier: HostTier;
  readonly memoryLimitMB: number;
  readonly heapLimitMB?: number;
  readonly cpuCount: number;
  readonly runtime: RuntimeKind;
  readonly wasmCapability: WasmCapability;
}

export interface RuntimeProfileOptions {
  /** Optional explicit V8/host heap ceiling in MiB to combine via min() with OS/cgroup limits. */
  heapLimitMB?: number;
}

export interface BackendSelectionInput {
  engine?: "full" | "lite";
  op?: "import" | "export" | "transcode" | "process";
  isBinaryAdapter?: boolean;
  isAssAdapter?: boolean;
  isObjectInput?: boolean;
  preferred?: "auto" | "wasm" | "js";
  profile?: RuntimeProfile;
  heapLimitMB?: number;
  memoryUnderPressure?: boolean;
}

const WASM_GC_PROBE = new Uint8Array([
  0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, 0x01, 0x05, 0x01, 0x5f, 0x01, 0x7f, 0x00,
]);

const MIB = 1024 * 1024;
const LOW_MEMORY_MB = 1024;
const BALANCED_MEMORY_MB = 2048;

interface NodeProcessLike {
  versions?: { node?: string };
  getBuiltinModule?: (name: string) => unknown;
  memoryUsage?: () => { rss?: number };
}

interface NodeFsLike {
  existsSync(path: string): boolean;
  readFileSync(path: string, enc: string): string;
}

interface NodeOsLike {
  totalmem(): number;
  availableParallelism?: () => number;
  cpus?: () => unknown[];
}

interface NodeV8Like {
  getHeapStatistics?: () => { heap_size_limit?: number };
}

function getNodeProcess(): NodeProcessLike | undefined {
  const g = globalThis as { process?: NodeProcessLike };
  return g.process;
}

function isCloudflareWorkers(): boolean {
  const g = globalThis as { navigator?: { userAgent?: string } };
  return g.navigator?.userAgent === "Cloudflare-Workers";
}

/** Probe whether the current JS engine supports WasmGC. */
export function supportsWasmGc(): boolean {
  try {
    return typeof WebAssembly !== "undefined" && WebAssembly.validate(WASM_GC_PROBE);
  } catch {
    return false;
  }
}

/** Detect WasmGC / linear Wasm / no Wasm availability. */
export function detectWasmCapability(): WasmCapability {
  if (typeof WebAssembly === "undefined") return "none";
  if (isCloudflareWorkers()) return "none";
  const proc = getNodeProcess();
  if (typeof proc?.versions?.node === "string" && typeof proc.getBuiltinModule !== "function") {
    return "none";
  }
  return supportsWasmGc() ? "wasm-gc" : "wasm-linear";
}

function readCgroupMemoryLimitBytes(proc: NodeProcessLike): number | null {
  if (typeof proc.getBuiltinModule !== "function") return null;
  try {
    const fs = proc.getBuiltinModule("node:fs") as NodeFsLike | undefined;
    if (!fs) return null;
    for (const filePath of [
      "/sys/fs/cgroup/memory.max",
      "/sys/fs/cgroup/memory/memory.limit_in_bytes",
    ]) {
      if (!fs.existsSync(filePath)) continue;
      const raw = String(fs.readFileSync(filePath, "utf8")).trim();
      if (!raw || raw === "max") continue;
      const bytes = Number(raw);
      if (Number.isFinite(bytes) && bytes >= 64 * MIB && bytes < 1024 * 1024 * 1024 * MIB) {
        return bytes;
      }
    }
  } catch {
    // Ignore non-Linux / permission errors.
  }
  return null;
}

function computeTier(memoryLimitMB: number, cpuCount: number): HostTier {
  return memoryLimitMB <= LOW_MEMORY_MB || cpuCount <= 1
    ? "constrained"
    : memoryLimitMB <= BALANCED_MEMORY_MB || cpuCount <= 2
      ? "balanced"
      : "high";
}

function clampProfileHeap(profile: RuntimeProfile, heapLimitMB?: number): RuntimeProfile {
  if (typeof heapLimitMB !== "number" || !Number.isFinite(heapLimitMB) || heapLimitMB <= 0) {
    return profile;
  }
  const roundedHeap = Math.round(heapLimitMB);
  const memoryLimitMB = Math.min(profile.memoryLimitMB, roundedHeap);
  const mergedHeap =
    profile.heapLimitMB !== undefined ? Math.min(profile.heapLimitMB, roundedHeap) : roundedHeap;
  return {
    ...profile,
    memoryLimitMB,
    heapLimitMB: mergedHeap,
    tier:
      profile.runtime === "workers" || profile.runtime === "edge"
        ? "constrained"
        : computeTier(memoryLimitMB, profile.cpuCount),
  };
}

/** Inspect host memory, CPU parallelism, runtime kind, and WebAssembly capability. */
export function detectRuntimeProfile(options?: RuntimeProfileOptions): RuntimeProfile {
  const wasmCapability = detectWasmCapability();
  const explicitHeapMB = options?.heapLimitMB;
  if (isCloudflareWorkers()) {
    return clampProfileHeap(
      { tier: "constrained", memoryLimitMB: 128, cpuCount: 1, runtime: "workers", wasmCapability },
      explicitHeapMB,
    );
  }
  const proc = getNodeProcess();
  if (typeof proc?.versions?.node !== "string") {
    const g = globalThis as { navigator?: { hardwareConcurrency?: number }; document?: unknown };
    const isBrowser = typeof g.document !== "undefined";
    const cpuCount = Math.max(1, Math.trunc(g.navigator?.hardwareConcurrency ?? 1));
    if (isBrowser) {
      const tier: HostTier = cpuCount <= 2 ? "balanced" : "high";
      return clampProfileHeap(
        { tier, memoryLimitMB: 2048, cpuCount, runtime: "browser", wasmCapability },
        explicitHeapMB,
      );
    }
    return clampProfileHeap(
      { tier: "constrained", memoryLimitMB: 256, cpuCount: 1, runtime: "edge", wasmCapability },
      explicitHeapMB,
    );
  }

  let totalMemBytes: number | null = null;
  let cpuCount = 1;
  if (typeof proc.getBuiltinModule === "function") {
    try {
      const os = proc.getBuiltinModule("node:os") as NodeOsLike | undefined;
      if (os) {
        totalMemBytes = os.totalmem();
        cpuCount =
          typeof os.availableParallelism === "function"
            ? os.availableParallelism()
            : Array.isArray(os.cpus?.())
              ? os.cpus!().length
              : 1;
      }
    } catch {
      // Ignore unavailable os module.
    }
  }

  const cgroupBytes = readCgroupMemoryLimitBytes(proc);
  let effectiveBytes = totalMemBytes;
  if (cgroupBytes !== null) {
    effectiveBytes = effectiveBytes !== null ? Math.min(effectiveBytes, cgroupBytes) : cgroupBytes;
  }

  let detectedHeapBytes: number | null = null;
  if (typeof proc.getBuiltinModule === "function") {
    try {
      const v8 = proc.getBuiltinModule("node:v8") as NodeV8Like | undefined;
      const heapLimit = v8?.getHeapStatistics?.()?.heap_size_limit;
      if (typeof heapLimit === "number" && Number.isFinite(heapLimit) && heapLimit > 0) {
        detectedHeapBytes = heapLimit;
        effectiveBytes = effectiveBytes !== null ? Math.min(effectiveBytes, heapLimit) : heapLimit;
      }
    } catch {
      // Ignore unavailable v8 module.
    }
  }

  const memoryLimitMB = effectiveBytes !== null ? Math.round(effectiveBytes / MIB) : 512;
  const heapLimitMB = detectedHeapBytes !== null ? Math.round(detectedHeapBytes / MIB) : undefined;
  const baseProfile: RuntimeProfile = {
    tier: computeTier(memoryLimitMB, cpuCount),
    memoryLimitMB,
    ...(heapLimitMB !== undefined ? { heapLimitMB } : {}),
    cpuCount,
    runtime: "node",
    wasmCapability,
  };
  return clampProfileHeap(baseProfile, explicitHeapMB);
}

/** Check whether Node RSS memory usage exceeds the given fraction of the host limit. */
export function isMemoryUnderPressure(
  profile: RuntimeProfile = detectRuntimeProfile(),
  thresholdRatio = 0.7,
  heapLimitMB?: number,
): boolean {
  const effective = clampProfileHeap(profile, heapLimitMB);
  const proc = getNodeProcess();
  if (typeof proc?.memoryUsage !== "function" || !effective.memoryLimitMB) return false;
  try {
    const rssMB = (proc.memoryUsage().rss ?? 0) / MIB;
    return rssMB >= effective.memoryLimitMB * thresholdRatio;
  } catch {
    return false;
  }
}

/** Select the recommended backend ("js" or "wasm") for a given operation & host profile. */
export function selectRecommendedBackend(input: BackendSelectionInput = {}): "js" | "wasm" {
  const preferred = input.preferred ?? "auto";
  if (preferred === "wasm" || preferred === "js") return preferred;

  const profile = input.profile
    ? clampProfileHeap(input.profile, input.heapLimitMB)
    : detectRuntimeProfile(
        input.heapLimitMB !== undefined ? { heapLimitMB: input.heapLimitMB } : undefined,
      );
  if (profile.tier === "constrained" || profile.wasmCapability === "none") return "js";

  const pressure = input.memoryUnderPressure ?? isMemoryUnderPressure(profile);
  const engine = input.engine ?? "full";
  if (engine === "full") {
    if (profile.wasmCapability !== "wasm-gc") return "js";
    return pressure ? "js" : "wasm";
  }

  if (profile.tier === "balanced" && (profile.wasmCapability !== "wasm-gc" || pressure)) {
    return "js";
  }

  const op = input.op ?? "import";
  if (op === "import") {
    if (input.isObjectInput) return "js";
    return input.isBinaryAdapter ? "wasm" : "js";
  }
  if (op === "export") {
    return input.isAssAdapter || input.isBinaryAdapter ? "wasm" : "js";
  }
  if (op === "transcode") {
    return "wasm";
  }
  return "js";
}
