# 独立 Adapter 包模板（dan-any v3）

> 用途：在 dan-any 主仓库之外（或主仓库 `adapters/` 内）新建一个平台格式适配器包。
> 参考范例：`dan-any-ext-ass`（ASS 官方独立包）。
> 模板文件以 `.example` 结尾，复制后去掉后缀并替换 `<...>` 占位符。

## 1. 创建模块

```text
my-adapter/
├── moon.mod                 # 复制 moon.mod.example
└── src/
    └── format/              # 格式名（如 json / xml / pb）
        ├── moon.pkg         # 复制 moon.pkg.example
        └── adapter.mbt      # 复制 adapter.mbt.example
```

`moon.mod` 只允许依赖：

- `ani-uni/dan-any-proto`（生成类型）
- `ani-uni/dan-any-core`（公开 API）
- `ani-uni/dan-any-util-adapter-common`（可选：颜色/文本/JSON/XML 工具）
- 第三方库（`moonbitlang/*`、`Milky2018/xml` 等）

**不允许**依赖其它格式的 adapter 模块（同平台 `-common` 共享包除外）。
CI 可运行 `./scripts/check-adapter-independence.sh` 校验。

## 2. 实现契约（必须）

1. **只接收原始 Bytes**：`import_bytes(bytes, idp)`；不写数据库、不做网络 IO、不扫描文件系统。
2. **原始字节内嵌**：整块放入 `ImportBatch.attachments`（`sha256` + `data`），
   `OriginLink.locator` 用 `Ordinal`/`ByteRange` 定位单条记录 → `byte_fidelity = EXACT_BYTE`。
3. **三段规则**（计划 §3.11）：
   - 原始位图/字段 → `OriginRecord.extensions`（`payload_type = "<platform>.<name>"`）；
   - 有跨平台语义 → 投影成标准字段（Placement / tags / FontStyle / content）；
   - 纯平台语义 → 只留扩展载荷。
4. **时间**：发送时间进 `Danmaku.send_time`（秒级源 `nanos=0`）；小数秒解析用
   `@time.decimal_seconds_to_ms`（精确十进制、最近毫秒、半值远离零）；未知不伪造。
5. **weight/热度**：原始信号进扩展；计算结果进 `ImportBatch.weight_signals`
   （`algorithm_id = "dan_any.<platform>.convert"`，版本化）。
6. **保真**：`OriginRecord.fidelity` 必须设置；有损记录 `semantic_fidelity = PARTIAL`
   并在 `PreservationReport.field_losses` 写明字段与原因。
7. **验证**：每条记录必须通过 `@validation.validate_record`（0 issues），写进测试。
8. **记录 ID**：平台有稳定 ID → 直接用作 `DanmakuRecord.id` 并参与 `origin_id_v1`；
   无稳定 ID → 用注入的 `&RecordIdProvider` 生成 UUIDv7。

## 3. 注册与使用（宿主侧）

```moonbit
let registry = @adapter_api.Registry::new()
registry.register(MyAdapter::new())
let batch = registry.get("dan_any.adapter.<platform>-<format>").unwrap()
  .import_bytes(raw_bytes, idp)
```

## 4. 测试清单

- [ ] `moon test`（native/js/wasm/wasm-gc 四目标）
- [ ] 字段映射表（写在 `src/format` 头注释）
- [ ] 原始字节恢复（附件 + locator）
- [ ] 保真等级与损失报告
- [ ] `validate_record` 全绿
- [ ] detect 不与其它格式误判（至少 2 个反例）
- [ ] `./scripts/check-adapter-independence.sh`

## 5. 发布

- MoonBit 包名：`<scope>/dan-any-adapter-<platform>-<format>`
- 版本从 `0.1.0` 起独立版本化；主仓库升级时只依赖公开 API 与生成协议。
