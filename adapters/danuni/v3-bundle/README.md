# danuni-bundle adapter

源格式：danuni 项目组内 v3 交换协议 `DanmakuBundle`（protobuf，`dan_any.v3` 包的原生容器），不是外部平台弹幕格式。本模块直接导入/导出该原生容器（`DanmakuBundle` ↔ `DanmakuBundle` 直通）。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.danuni-v3-bundle` |
| platform | `danuni` |
| carrier | `bundle` |
| format_version | `Some("v3")` |
| source | `None` |
| format_string() | `danuni.v3.bundle` |

`detect()` 依据：整体能按 `DanmakuBundle` 解码，且 `header.format_version == 1` 或任一集合（`records`/`origins`/`origin_links`/`attachments`/`weight_signals`）非空；空字节与无关字节解码成全默认 bundle，不构成正向证据。

## 源格式字段 → v3 映射

| 源字段（`DanmakuBundle`） | v3 目标（`DanmakuBundle`） |
|---|---|
| `header.format_version` | 仅导入闸门：必须为 `1U`，否则 `UnsupportedFeature` |
| `header.title` / `header.media` | 不消费；导出时由 `DanuniV3BundleTransformer.title` 与空 `media` 重建 |
| `records` | `records`（逐条语义验证） |
| `origins` | `origins`（保真信息在 `OriginRecord.fidelity` 内） |
| `origin_links` | `origin_links` |
| `attachments` | `attachments` |
| `weight_signals` | `weight_signals` |
| `relations` | `relations` |
| `merge_groups` | `merge_groups` |
| — | `preservation`：导入侧置 `None`（原生数据自带保真信息） |

不消费字段：`header.title`、`header.media`（导出单独提供）。records 等集合均为逐消息直通，不做平台语义投影。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| 无 | 本模块不构造 `ExtensionPayload`；v3 原生记录已自带 `OriginRecord.extensions` |

## 导出与有损标记

- 输出形态：`DanmakuBundle` 序列化字节；`header = {format_version: 1, title: 配置值, media: []}`，其余集合取 `DanmakuBundle` 同名字段。
- 标记：`dan_any` / `danuni` 标记不适用——这是 v3 原生容器，不经反向转换器，无 `dan_any` 产物键或升级 tip。
- 原生还原：原生 v3 数据直通；不生成 BlobAttachment、RecordLocator 或 `PreservationReport`。
- 跨格式嵌入：无载体位，外部平台记录不会被本适配器内嵌；由各平台 adapter 自己的 transformer 负责。
- 有损拒绝：不做有损转换；`validate` 开启时任一记录校验失败 → `MalformedInput`（含 `code@path`）；`format_version != 1` → `UnsupportedFeature`。
