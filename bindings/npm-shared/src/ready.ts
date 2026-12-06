/** JS 包没有异步初始化：ready 是已完成的 Promise，导出它只为与 WASM 包 @ani-uni/dan-any 的用法一致（两边都能 await）。 */
export const ready: Promise<void> = Promise.resolve();
