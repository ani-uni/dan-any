# Adapter 包模板

> 用途：在主仓库 `adapters/<platform>/<carrier>/` 内新增官方适配器子包，或在主仓库之外新建独立第三方适配器模块。
> 模板文件以 `.example` 结尾，复制后去掉后缀并替换 `<...>` 占位符。

## 1. 目录结构

### 主仓库内新增子包（单模块 `ani-uni/dan-any/v3`）

仓内所有包同属根 `moon.mod`（`ani-uni/dan-any/v3`），**无需**单独 `moon.mod`：

```text
adapters/<platform>/<carrier>/
└── src/
    └── <format>/                      # json / xml / pb / sqlite 等
        ├── moon.pkg                   # 复制 moon.pkg.example
        ├── adapter.mbt                # 复制 adapter.mbt.example
        ├── transformer.mbt            # 可选：支持导出时复制 transformer.mbt.example
        ├── weight_formula.mbt         # 可选：平台有权重/点赞信号时复制 weight_formula.mbt.example
        ├── downgrade.mbt              # 可选：产出 content.native 时复制 downgrade.mbt.example
        ├── contract_test.mbt          # 复制 contract_test.mbt.example
        └── session_parity_test.mbt    # 有 ExportSession 时复制 session_parity_test.mbt.example
```

### 主仓库外独立模块

在模块根额外复制 `moon.mod.example` 为 `moon.mod`（依赖 `ani-uni/dan-any/v3`）。

### 依赖边界

适配器子包只允许依赖：

- `ani-uni/dan-any/v3/generated/dan-any-proto/...`
- `ani-uni/dan-any/v3/core/dan-any-core/...`
- `ani-uni/dan-any/v3/utils/adapter-common/...`
- 同平台共享语义包 `adapters/<platform>/common/src/...`（可选）
- 第三方库（`moonbitlang/*`、`Milky2018/xml` 等）

**禁止**依赖其它平台的适配器包；仓内由 `./scripts/check-adapter-independence.sh` 校验。

## 2. 统一实现契约

1. **纯字节输入与真实 `detect`**：
   - `import_bytes(bytes, idp)` 只接收已解压字节，不做网络/文件 IO、不做格式解压；
   - `detect(bytes)` 必须基于结构特征判定，不得用试导入伪装；
   - 二进制载体（`pb` / `binpb` / `sqlite` / `bundle`）绝不走文本编码归一，新增二进制载体须同步登记 `core/dan-any-core/src/parser` 与 `bindings/npm-shared/src/client.ts` 两侧判定表。
2. **共享 `OriginMeta` 与原生 `platform_id`**：
   - 共享字段（`platform` / `format` / `source_media` / `adapter_id` / `adapter_version` / `default_fidelity`）以及文档/分片级扩展（如 `<platform>.doc`）放入 `DanmakuBundle.origin_metas`，`OriginRecord.meta_index` 指向对应索引；
   - `OriginRecord.fidelity` 仅在与 `OriginMeta.default_fidelity` 不同（如单条 `FIDELITY_PARTIAL`）时写入；
   - 平台原生弹幕 ID 直接写入 `OriginRecord.platform_id`（单条弹幕级 ID，不得填视频/分片级 ID），不再写 `dan_any.platform_id` 扩展；
   - 扩展载荷采用 `{ payload_type, data }`，通过 `@json_ext.find_origin_ext` / `@json_ext.read_origin_ext_object` 读取。
3. **无适配器内去重与身份回退**：
   - 适配器不做导入期去重（由 `core/dan-any-core/src/processing/import_dedupe` 统一处理）；
   - 有稳定平台 ID 时作 `DanmakuRecord.id` 与 `origin_id_v1` 输入；无稳定 ID 时用注入的 `&@identity.RecordIdProvider` 生成记录 ID，并用 `@identity.DigestOriginTracker` 生成确定性来源 ID。
4. **原始字节恢复与保真**：
   - 原始字节整块存入 `DanmakuBundle.attachments`（`sha256` + `data`），`OriginLink.locator` 用 `Ordinal` / `ByteRange` 定位单条记录 → `byte_fidelity = FIDELITY_EXACT_BYTE`；
   - 语义有损项写入 `PreservationReport.field_losses`，对应来源 `semantic_fidelity = FIDELITY_PARTIAL`；
   - 每条导入记录须通过 `@validation.validate_record`（0 issues）。
5. **时间与进度**：
   - 小数秒解析用 `@time.decimal_seconds_to_ms`（精确十进制，半值远离零）；未知发送时间不伪造；
   - 导入循环接入 `@progress.begin_import_batch` / `report_advance` / `finish_import_batch`，导出循环接入 `@progress.report_advance`。
6. **反向导出与无损内嵌载体**：
   - 使用 `@dan_any.select_primary_origins`、`@dan_any.classify_origin_opt`、`@dan_any.resolve_carrier_action(..., metas=batch.origin_metas)`；
   - 内嵌载体恢复使用 `@dan_any.decode_embedded` + `@dan_any.build_restored_origin(..., meta_index=...)`，`Lossy` 产物重导入必须抛 `AdapterError::LossyReimportRejected`；
   - 实现 `<Stem>ExportSession`（`new` / `new_with_config` / `step(budget)`）与 `StreamParsable` / `import_bytes_with_config` / `export_bytes_with_config`。
7. **可选插件依赖注入**：
   - 权重/点赞信号：导出 `WEIGHT_FORMULA_PLATFORM` 与 `weight_formula_profile()`（`weight_formula.mbt`）；
   - 高级弹幕降级：导出 `DOWNGRADE_PLATFORM` 与 `downgrade_native()`（`downgrade.mbt`）。

## 3. 主仓库接入清单

在仓内新增适配器时，需同步登记：

- [ ] `adapters/all/src/all/`：注册适配器/转换器（及可选 `weight_formula` / `downgrade` 表项）
- [ ] `scripts/packages-manifest.json`：登记子包清单，并运行 `./scripts/generate-code.sh`
- [ ] `core/dan-any-lite/`：同步实现 Lite 导入/导出/检测及（如有）点赞字段，满足 Full ↔ Lite 同步门禁
- [ ] `interop/`：补充 JS 与 WASM 逐字节一致性测试

## 4. 验证清单

```sh
./scripts/generate-code.sh
moon check
moon test
moon test --target js
moon test --target wasm
moon test --target wasm-gc
./scripts/check-generated.sh
./scripts/check-adapter-independence.sh
./scripts/check-exports.sh
./scripts/check-lite-sync.sh
(cd interop && vp test)
```
