# Adapter 约定

- 全仓库单模块 `ani-uni/dan-any/v3`；adapter 是子包 `ani-uni/dan-any/v3/adapters/<platform>/<carrier>/src/...`。
- `AdapterInfo` 字段 `{ id, version, platform, carrier, format_version?, source? }`，`id` 是不透明唯一标识，
  调用方从结构化字段取平台/载体/来源，不解析 id。`format_string()` 生成
  `platform[.format_version].carrier[.source]`，与模块名后缀对应。`source` 仅在平台+载体不足时加
  （bili-pb-command / bili-json-up / bili-pb-bstar；animeko-sqlite 用 carrier=sqlite，无 source）。
- 每个 `adapters/<platform>/<carrier>` 是独立子包，只依赖
  `ani-uni/dan-any/v3/generated/dan-any-proto`、`ani-uni/dan-any/v3/core/dan-any-core`、
  `ani-uni/dan-any/v3/utils/adapter-common`、同平台 `-common` 与第三方库。不得依赖其它格式 adapter；
  `./scripts/check-adapter-independence.sh` 校验（例外见脚本：bili-pb-bstar、danuni v2 系列）。
- Adapter 只接收**已解压**字节，不做解压或格式嗅探；解压/识别在 `core/dan-any-core/src/parser`。
- 原始字节内嵌 `DanmakuBundle.attachments`（`sha256 + data`）；记录级用 `RecordLocator`。
- 平台字段进 `OriginRecord.extensions`（`payload_type = "<platform>.<name>"`）。三段规则：
  原始字段进扩展 → 有跨平台语义的投影成标准字段 → 纯平台语义只留扩展。
- 时间用 `core/time.decimal_seconds_to_ms`；`uint32` 位置溢出显式报错，不截断；未知时间不伪造。
- 权重/热度：原始信号进扩展；计算结果进 `DanmakuBundle.weight_signals`（算法 id 版本化）。
- 导入记录必须通过 `@validation.validate_record`；有损转换写 `PreservationReport.field_losses`
  并在 `OriginRecord.fidelity` 标注 `PARTIAL`。
- 平台原生 ID 有则用作 `DanmakuRecord.id` 并参与 `origin_id_v1`；无则由注入的 `RecordIdProvider` 生成 UUIDv7。
- 额外配置/关联数据统一经 `DanmakuAdapter::import_bytes_with_config` / `DanmakuTransformer::export_bytes_with_config`
  （及 `<Stem>ExportSession::new_with_config`）透传 protobuf 字节；通用配置在
  `proto/dan_any/v3/adapter_options.proto`（`AdapterImportOptions` / `AdapterExportOptions`），ASS 专用配置在
  `proto/dan_any/v3/ass.proto`（`AssOptions`），解码与字段能力校验复用 `core/.../adapter_api/options.mbt`。
- 新增 adapter：复制 `templates/adapter-package/`，补最小样本测试（导入映射/原始字节恢复/保真/验证全绿）。
- 产出 `content.native` 的 adapter 可导出 `DOWNGRADE_PLATFORM` 与 `downgrade_native(NativeDowngradeInput) -> NativeDowngradeResult?`，并在 `adapters/all` 注册到总打包降级表供 `native-downgrade` 插件按需依赖注入；导出侧遇到 `TAG_DOWNGRADED` 时不得从扩展还原高级池/高级样式，颜色统一用 `0xAARRGGBB`。
- 含默认权重公式或点赞计数信号的 adapter 可导出 `WEIGHT_FORMULA_PLATFORM` 与 `weight_formula_profile() -> WeightFormulaProfile`，并在 `adapters/all` 注册到总打包权重表供 `weight-formula` 插件按需依赖注入（插件内不再硬编码全量平台表）。

- Lite Bili PB/BStar 的省略 color 字段必须用 proto3 默认 0（黑）；PB/XML/UP JSON 的 mode 7/8/9 转普通 placement 时仍应保留 Lite 原生 mode flag，避免 native-downgrade 误判普通 JSON/脚本正文。Lite 降级不依赖 Full，成功清除 mode flag 并设置 DOWNGRADED。
