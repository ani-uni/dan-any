// dan-any WASM loader（ABI v1）。
// 用法（Node）：
//   import { loadDanAnyFromFile } from "./loader.mjs";
//   const abi = await loadDanAnyFromFile("./dist/dan-any.wasm");
//   const response = abi.process(requestBytes); // Uint8Array
// 浏览器：const abi = await loadDanAny(await fetch(url).then(r => r.arrayBuffer()));

export const ABI_VERSION = 1;

/**
 * 加载 dan-any WASM 模块。
 * @param {BufferSource | Response | Promise<BufferSource | Response>} source
 * @returns {Promise<{abiVersion: () => number, process: (request: Uint8Array) => Uint8Array, release: () => void, exports: WebAssembly.Exports}>}
 */
export async function loadDanAny(source) {
  const { instance } = await WebAssembly.instantiate(source, {});
  const e = instance.exports;
  for (const name of [
    "dan_any_abi_version",
    "dan_any_alloc",
    "dan_any_input_write_byte",
    "dan_any_process",
    "dan_any_result_len",
    "dan_any_result_read_byte",
    "dan_any_release",
  ]) {
    if (typeof e[name] !== "function") {
      throw new Error(`dan-any WASM 模块缺少导出函数 ${name}`);
    }
  }
  const version = e.dan_any_abi_version();
  if (version !== ABI_VERSION) {
    throw new Error(
      `dan-any ABI 版本不匹配：loader=${ABI_VERSION}，模块=${version}`,
    );
  }
  return {
    abiVersion: () => version,
    /**
     * 发送 Request（Uint8Array）并返回 Response（Uint8Array）。
     * 业务状态在 Response.status；传输失败抛异常。
     * @param {Uint8Array} request
     * @returns {Uint8Array}
     */
    process(request) {
      const input = request instanceof Uint8Array ? request : new Uint8Array(request);
      e.dan_any_release();
      const cap = e.dan_any_alloc(input.length);
      if (cap !== input.length) {
        throw new Error(`dan-any ABI alloc 失败：期望 ${input.length}，得到 ${cap}`);
      }
      for (let i = 0; i < input.length; i++) {
        e.dan_any_input_write_byte(i, input[i]);
      }
      const status = e.dan_any_process(input.length);
      if (status !== 0) {
        throw new Error(`dan-any ABI 传输失败：${status}`);
      }
      const len = e.dan_any_result_len();
      const out = new Uint8Array(len);
      for (let i = 0; i < len; i++) {
        out[i] = e.dan_any_result_read_byte(i);
      }
      return out;
    },
    /** 释放模块内缓冲；释放后不得再读取结果 */
    release() {
      e.dan_any_release();
    },
    /** 原始导出（高级用法） */
    exports: e,
  };
}

/**
 * Node 便捷入口：从文件加载。
 * @param {string} path
 */
export async function loadDanAnyFromFile(path) {
  const { readFile } = await import("node:fs/promises");
  return loadDanAny(await readFile(path));
}
