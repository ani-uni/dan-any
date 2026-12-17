---
name: streaming-parallel-design
description: 流式会话与并行的边界：native 线程不能用闭包捕获，JS 宿主并行在 parallel.ts
metadata:
  type: project
---

流式会话与并行的边界：

- **流式会话**：`proto/dan_any/abi/v1/abi.proto` 定义 `streamOpen/streamPush/streamFinish/streamPull/streamClose/streamSetStore`
  （`Request.payload` 的 `oneof` 分支），旧整块 op 保留供 conformance/interop。dispatch 用模块级会话 Map，
  调用方必须 close。JS/WASM client 的 `createStream()` 返回同步会话，独立于整批 `import` 的 FRAMES 路径：
  `push(chunk)` 逐块喂入，`finish()` 得到记录数，`pull()` 取出 DanmakuBundle 字节。`byteStore`
  可注入宿主随机读存储（WASM full 不支持）。
- **流式内存边界**：`core/dan-any-core/src/stream` 对 bili XML 实现逐条流式（push 阶段切 `<d ...></d>` 单条解析、
  边读边写）；JSON 类走通用数组增量切分，bili/tucao XML 走 `<d>` 边界，iqiyi XML 走 `<bulletInfo>` 边界，
  PB + danuni-v3-bundle 走 repeated 字段切分；animeko-sqlite 走文件直读 + 有界页缓存；
  generic/ass 走增量 Dialogue 行 + 缓存原始 Style/Format 行。`adapter.import_bytes` 仍要完整 `Bytes`、
  去重要整批、帧缓冲整体驻留，所以峰值仍与解压后大小线性相关。禁止在注释/文档中宣称
  "内存与文件大小解耦"。moonzip 的 gzip.Reader 只解一个成员，多成员 gzip 后续成员静默丢弃
  （parser.decompress 同样）。
- **并行边界**：MoonBit 引用计数非原子；跨线程闭包捕获函数值/job payload 是 UB。core 保持串行确定性驱动；
  **真正的并行在宿主 TS 层** `bindings/npm-shared/src/parallel.ts`（`runJobsParallel`：有界并发、
  按 index 排序、错误隔离；`mode:"sequential"` 完全无 Worker）。WASM 多实例编排在
  `bindings/wasm/src/ts/instance-pool.ts`（每作业一个独立线性内存实例）。

**How to apply:** 后续若要做 native 真并行，必须先解决所有权边界（纯 native handle / 顶层函数入口），
不要在 core 里直接 spawn 捕获闭包；adapter 流式化要用逐条状态机替换 `import_bytes`，否则内存仍线性。
