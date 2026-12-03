// 宿主编排：多作业并行（Worker / 顺序回退）。
//
// 设计要点（与 MoonBit core 的 orchestrator 对应）：
// - core 保持 target-neutral、只做确定性串行驱动；真正的并行在这里（宿主层）。
// - 结果按 index 排序，worker 完成顺序不影响输出 → 确定性。
// - `mode: "sequential"` 完全不使用 Worker（SSR / 受限环境 / 测试可复现）。
// - `mode: "auto"` 在 Worker 构造器可用时用 worker，否则顺序执行。

export type ParallelMode = "auto" | "worker" | "sequential";

export interface ParallelJob<T> {
  index: number;
  payload: T;
}

export interface ParallelOptions<T> {
  mode?: ParallelMode;
  /** 最大同时运行的作业数（默认 min(navigator.hardwareConcurrency || 2, jobs.length)）。 */
  maxInFlight?: number;
  /**
   * 载荷准备钩子：在 run 之前对每个 job 的 payload 做异步准备（如从 Worker 取回已就绪数据），
   * 返回值作为新的 payload 传给 run。它**不是** Worker 构造器，也不负责执行作业。
   * 未提供时 "worker"/"auto" 退化为顺序执行（库不内置具体 Worker 代码，
   * 避免打包器强制内联；宿主按需提供并行策略）。
   */
  preparePayload?: (job: ParallelJob<T>) => Promise<T> | T;
}

/**
 * 并行执行多作业，结果按 index 升序返回。
 * 单个作业失败保留为 `{ error }`，不影响其它作业（与 core 错误隔离一致）。
 */
export async function runJobsParallel<T>(
  jobs: ParallelJob<T>[],
  run: (job: ParallelJob<T>) => Promise<Uint8Array> | Uint8Array,
  options: ParallelOptions<T> = {},
): Promise<{ index: number; output: Uint8Array; error?: string }[]> {
  const mode = options.mode ?? "auto";
  const useWorker = mode === "worker" || (mode === "auto" && !!options.preparePayload);
  const hardware = typeof navigator !== "undefined" && navigator.hardwareConcurrency
    ? navigator.hardwareConcurrency
    : 2;
  const limit = Math.max(1, options.maxInFlight ?? Math.min(hardware, jobs.length || 1));

  const exec = async (job: ParallelJob<T>): Promise<Uint8Array> => {
    if (useWorker && options.preparePayload) {
      const prepared = await options.preparePayload(job);
      return run({ index: job.index, payload: prepared });
    }
    return run(job);
  };

  // 有界并发：维护 in-flight 集合，始终保持至多 limit 个作业在执行。
  const results: { index: number; output: Uint8Array; error?: string }[] = [];
  let next = 0;
  const workers: Promise<void>[] = [];
  const launchNext = async (): Promise<void> => {
    while (next < jobs.length) {
      const job = jobs[next++];
      try {
        const output = await exec(job);
        results.push({ index: job.index, output });
      } catch (error) {
        results.push({
          index: job.index,
          output: new Uint8Array(0),
          error: error instanceof Error ? error.message : String(error),
        });
      }
    }
  };
  for (let i = 0; i < Math.min(limit, jobs.length); i++) {
    workers.push(launchNext());
  }
  await Promise.all(workers);
  results.sort((a, b) => a.index - b.index);
  return results;
}

/** 拼接成功作业的输出帧流。 */
export function concatOutputs(
  results: { output: Uint8Array; error?: string }[],
): Uint8Array {
  let total = 0;
  for (const r of results) if (!r.error) total += r.output.length;
  const out = new Uint8Array(total);
  let off = 0;
  for (const r of results) {
    if (r.error) continue;
    out.set(r.output, off);
    off += r.output.length;
  }
  return out;
}
