// WASM 多实例编排：每个作业在独立的 WASM 线性内存实例上执行。
//
// 为什么需要多实例：单个 WASM 实例的会话表与线性内存是模块级的；
// 并行处理多个作业时，若共用一个实例，会话 handle 与缓冲区会互相干扰。
// 多实例天然隔离：每个实例有自己的会话表、输入/输出缓冲，结果按 index 归位。
//
// 与 core/orchestrator 的确定性规则一致：作业携带 index，结果按 index 排序。

export interface WasmInstance {
  process(request: Uint8Array): Uint8Array;
  release(): void;
}

export interface WasmInstancePoolOptions {
  /** 实例数量（默认等于作业数，最多 8）。 */
  size?: number;
  /** 实例工厂：每次调用创建一个全新的 WASM 实例。 */
  factory: () => Promise<WasmInstance> | WasmInstance;
  /** 每个新实例创建后注入的 OP_ENV_SET Request 字节（与客户端构造时采集的值一致）。 */
  envRequest?: Uint8Array;
}

/** 创建固定大小的 WASM 实例池。 */
export async function createWasmInstancePool(
  options: WasmInstancePoolOptions,
): Promise<WasmInstance[]> {
  const size = Math.max(1, options.size ?? 8);
  const instances: WasmInstance[] = [];
  try {
    for (let i = 0; i < size; i++) {
      const inst = await options.factory();
      if (options.envRequest) inst.process(options.envRequest);
      instances.push(inst);
    }
  } catch (error) {
    // 任一实例创建失败：回滚已创建的实例，避免资源泄漏。
    for (const inst of instances) {
      try {
        inst.release();
      } catch {
        /* 释放失败不影响回滚 */
      }
    }
    throw error;
  }
  return instances;
}

/**
 * 在实例池上并行执行作业：每个作业独占一个实例，结果按 index 排序。
 * 错误隔离：process 抛错时该实例的会话表可能处于半完成状态，
 * 因此通过 onFailure 回收并替换该实例（不把受污染的实例归还池）。
 * 若未提供 onFailure，则释放该实例并从池中移除（退化为更少并发）。
 */
export async function runOnWasmPool<T>(
  jobs: { index: number; payload: T }[],
  pool: WasmInstance[],
  encode: (job: { index: number; payload: T }) => Uint8Array,
  decode: (bytes: Uint8Array) => Uint8Array,
  onFailure?: (failed: WasmInstance) => Promise<WasmInstance> | WasmInstance,
): Promise<{ index: number; output: Uint8Array; error?: string }[]> {
  const available = [...pool];
  const results: { index: number; output: Uint8Array; error?: string }[] = [];
  const pending: Promise<void>[] = [];

  async function worker() {
    while (available.length > 0 || jobs.length > 0) {
      const job = jobs.shift();
      if (!job) break;
      const instance = available.pop()!;
      let ok = false;
      try {
        const request = encode(job);
        const response = instance.process(request);
        results.push({ index: job.index, output: decode(response) });
        ok = true;
      } catch (error) {
        results.push({
          index: job.index,
          output: new Uint8Array(0),
          error: error instanceof Error ? error.message : String(error),
        });
        // 不归还受污染的实例；尝试回收并（可选）替换。
        try {
          instance.release();
        } catch {
          /* 忽略释放失败 */
        }
        if (onFailure) {
          try {
            available.push(await onFailure(instance));
          } catch {
            /* 替换失败则减少一个并发 */
          }
        }
      } finally {
        if (ok) available.push(instance);
      }
    }
  }

  for (let i = 0; i < Math.min(pool.length, jobs.length); i++) {
    pending.push(worker());
  }
  await Promise.all(pending);
  results.sort((a, b) => a.index - b.index);
  return results;
}
