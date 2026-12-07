---
name: byte-path-merge-progress
description: 字节级导入/摘要/投影、分片合并 job、auto 步长、heatmap 自动粒度与 detect 排序的边界
metadata:
  type: project
---

2026-12-07 为下游大文件反馈补齐的上游能力与约束：

- **batchSummary 性能口径**：默认 `include:[]` 只做顶层字段计数，不进入 record 内部；`include:["position"]` 才算 min/max，`["advanced","authors"]` 才扫 content/author。`scan_record` 对每条 record 只找一次 data(2) 并在 data 内单次遍历；作者去重用 `Map[Bytes,Bool]`（domain/id 长度前缀 key），不得回退到 Array 线性查重（385k 会 O(n²) 分钟级）。
- **splitBatch fullMetadata**：`meta` 必须保存完整偏移（tag_start/field_end 与 value_start/value_end），引用过滤用 message 的 value 区间；按 record_id 建 chunk 映射，从保留的 OriginLink 收集 origin_id 与 raw.sha256，只复制被引用的 origins/attachments；没有 raw.sha256 的 locator-only 附件整体保留，无 link 的分片保持原样，避免丢数据。
- **字节路径**：`client.importBytes()` 与 `import()` 共用同一导入会话，只在 `import()` 末尾做 `fromBinary(ImportBatchSchema)`；`importBytes` 返回原始 `ImportBatch` 字节。`batchSummary` / `projectBatch` 走 ABI `OP_BATCH_SUMMARY(29)` / `OP_BATCH_PROJECT(30)`，core 的 `wire` 包只读 tag/长度/边界，`batch_wire` 做摘要与按字段号的原样字节拷贝；空 mask = 该层全保留（含未知字段），非空只保留列出的字段号。`position_ms` 路径是 `records(1)→data(2)→time(1)→position_ms(1)`。不要改成 decode/re-encode，否则会丢未知字段并物化 JS 对象。
- **合并唯一实现**：`processing/batch_merge.mbt` 的 `MergeAccumulator` 同时服务同步 `merge_import_batches` 与 `MergeRun`（分片 job）。`OP_MERGE_BATCHES` 只有 `job_budget_units > 0` 且批次数 > 1 才建 job（把 `MergeRun` 放进现有 `active_jobs`，`OP_JOB_STEP` 复用），不传 `onProgress` 仍是单次调用、零额外开销。job 帧协议在 0/1 之外新增 2=错误文本（`run_job_step` 映射 `STATUS_CONVERT_ERROR`）。`budget` 单位是输入批次数，进度 `unit=STEPS, total=批次数`。
- **进度 auto**：`progressStepUnits` 缺省即 auto。records 口径：`total>20000 ? max(100, ceil(total/200)) : 100`；batches 口径（merge）：`max(1, ceil(total/200))`。JS 直调路径在 `component_*_job()` 拿到总数后算；ABI/WASM 首片用 100，拿到 `progress_state.total` 后重算。
- **heatmap 自动粒度**：`HeatmapConfig.granularity_ms=0` = 自动（不再报 `INVALID_GRANULARITY`），值为 `max(1, ceil(video_duration_ms/target_buckets))`，`target_buckets` 缺省 400；未设置 `granularity_ms` 仍是 1000。batch/HeatmapRun/HeatmapStream 三条路径必须同值，流式路径要求调用方给 duration。
- **detect 排序**：`adapters_from_hint` 与 `detect_all` 用 hint 分（slug/format > platform > carrier 扩展名/MIME）排序；`detect_group` 仍严格保留宿主传入顺序，不做排序。

**Why:** 这些是下游 worker 内存与进度反馈的直接落点，且几处语义容易回退（0=报错、decode 后投影、detect_group 排序）。
**How to apply:** 改 merge 时只改 `MergeAccumulator`，不要另写一套；新增字节级字段处理放 `wire`/`batch_wire`；改 heatmap 粒度时同步三条路径与 README；不要给 `detect_group` 加排序。
