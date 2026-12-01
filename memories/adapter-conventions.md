# Adapter 约定

- 全仓库单模块 `ani-uni/dan-any`；adapter 是子包 `ani-uni/dan-any/adapters/<platform>/<carrier>/src/...`。
- 命名：`dan-any-adapter-<platform>-<carrier>[-<source>]`；`AdapterInfo` 字段
  `{ id, version, platform, carrier, format_version?, source? }`，`id` 是不透明唯一标识，
  调用方从结构化字段取平台/载体/来源，不解析 id。`source` 仅在平台+载体不足时加
  （bili-pb-command / bili-json-up / bili-pb-bstar；animeko-sqlite 用 carrier=sqlite，无 source）。
- 每个 `adapters/<platform>/<carrier>` 是独立子包，只依赖 `dan-any-proto`、`dan-any-core`、
  `dan-any-util-adapter-common`、同平台 `-common` 与第三方库。不得依赖其它格式 adapter；
  `./scripts/check-adapter-independence.sh` 校验（唯一例外 `bili-pb-bstar → bili-pb/bili-common`）。
- Adapter 只接收**已解压**字节，不做解压或格式嗅探；解压/识别在 `core/dan-any-core/src/parser`
  （三模式：仅文件 / 文件+平台 / 文件+指定解析器）。
- 原始字节内嵌 `ImportBatch.attachments`（`sha256 + data`）；记录级用 `RecordLocator`。
- 平台字段进 `OriginRecord.extensions`（`payload_type = "<platform>.<name>"`）。三段规则：
  原始字段进扩展 → 有跨平台语义的投影成标准字段 → 纯平台语义只留扩展。
- 时间用 `core/time.decimal_seconds_to_ms`；`uint32` 位置溢出显式报错，不截断；未知时间不伪造。
- 权重/热度：原始信号进扩展；计算结果进 `ImportBatch.weight_signals`（算法 id 版本化）。
- 导入记录必须通过 `@validation.validate_record`；有损转换写 `PreservationReport.field_losses`
  并在 `OriginRecord.fidelity` 标注 `PARTIAL`。
- 平台原生 ID 有则用作 `DanmakuRecord.id` 并参与 `origin_id_v1`；无则由注入的 `RecordIdProvider` 生成 UUIDv7。
- 新增 adapter：复制 `templates/adapter-package/`，补最小样本测试（导入映射/原始字节恢复/保真/验证全绿）。
