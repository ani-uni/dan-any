---
name: streaming-parallel-design
description: 流式会话 ABI 与并行的边界：native 线程不能用闭包捕获，JS 宿主并行在 parallel.ts
metadata:
  type: project
---

2026-12-02 实现「多线程 + 防 OOM」时的定案与边界：

- **ABI 会话**：`proto/dan_any/abi/v1/abi.proto` 新增 `OP_STREAM_OPEN/PUSH/FINISH/PULL/CLOSE` + `StreamConfig`；旧整块 op 保留供 conformance/interop（对"删除旧 op"的有意偏离）。dispatch 用模块级 `stream_sessions` Map，调用方必须 CLOSE。JS/WASM client 的 `createStream()` 返回同步会话。
- **流式内存边界**：`core/dan-any-core/src/stream` 对 bili XML 实现真·逐条流式（push 阶段切 `<d ...></d>` 单条解析、边读边写，100MB 文件峰值 10MB）；逐条流式覆盖 31/33：JSON 类 20 个走通用数组增量切分（71MB JSON 峰值 9MB）、bili/tucao XML 走 `<d>` 边界（100MB XML 峰值 10MB）、iqiyi XML 走 `<bulletInfo>` 边界、7 个 PB + danuni-v3-bundle 走 repeated 字段切分；animeko-sqlite 走 CLI FileRangeSource 文件直读 + 有界页缓存（20MB DB 峰值 8MB）；generic/ass 走增量 Dialogue 行 + 缓存原始 Style/Format 行（47MB/1k 行峰值 12MB）。ABI/WASM 会话无文件句柄时 SQLite 显式回退整块（不谎称解耦）。注意：部分 JSON adapter 的 envelope 计数（如 vod 的 danum）在单条重建时语义不同，需按实际导出数据验证。gzip 为检测多成员会保留整块压缩流并在 finish 做整块 gunzip 复核；`adapter.import_bytes` 仍要完整 `Bytes`、去重要整批、帧缓冲整体驻留，所以峰值仍与解压后大小线性相关。禁止在注释/文档中宣称"内存与文件大小解耦"。moonzip 的 gzip.Reader 只解一个成员，多成员 gzip 后续成员静默丢弃（parser.decompress 同样）。
- **并行边界**：MoonBit 引用计数非原子；`Nanaloveyuki/sync` 的 `spawn` + owned_bytes 通道只能安全传字节，跨线程闭包捕获函数值/job payload 是 UB。曾实现 `parallel_native` 但 code review 判定 Critical（死锁 + UB），已移除。core orchestrator 保持串行确定性驱动；**真正的并行在宿主 TS 层** `bindings/npm-shared/src/parallel.ts`（`runJobsParallel`：有界并发、按 index 排序、错误隔离；`mode:"sequential"` 完全无 Worker）。
- **CLI 流式**：`stream-import` 子命令；native/js/wasm 用 `@fs.open` + `read_into` 真分块读，wasm-gc 在 `stream_io_wasmgc.mbt` 明确报错（x/fs 不支持 wasm-gc）。错误检查必须在写输出之前，否则空内容会覆盖已有文件。

**Why:** 这些边界来自 code review 的实测结论与 MoonBit 线程模型限制，重新实现时容易再次踩坑。
**How to apply:** 后续若要做 native 真并行，必须先解决所有权边界（纯 native handle / 顶层函数入口），不要在 core 里直接 spawn 捕获闭包；adapter 流式化要用逐条状态机替换 `import_bytes`，否则内存仍线性。
