# bili-pb-bstar adapter

解析 bilibili.tv / bili-intl / bili 东南亚（`com.bstar.intl`）的分段弹幕 PB；wire 格式与 `bili-pb` 完全相同（`DmSegMobileReply`），本模块是 **bili-pb 的 bstar 变体（薄翻译层）**，不重复实现解析与字段映射。

## 元信息字段

| 字段 | 值 | 来源 |
| --- | --- | --- |
| AdapterInfo.id | `dan_any.adapter.bili-pb-bstar` | `BILI_PB_BSTAR_ID` |
| version | `0.1.0` | `BILI_PB_BSTAR_VERSION` |
| platform | `bili` | `info()` |
| carrier | `pb` | `info()` |
| format_version | `None` | `info()` |
| source | `Some("bstar")` | `info()` |
| format_string() | `bili.pb.bstar` | 由 `platform.carrier.source` 推导（测试固化） |
| Transformer id | `dan_any.transformer.bili-pb-bstar` | `BILI_PB_BSTAR_TRANSFORMER_ID` |
| 平台常量 | `bstar` | `BSTAR_PLATFORM` |
| 权重算法 | `dan_any.bstar.convert` | `BSTAR_WEIGHT_ALGO` |

**身份说明**：`AdapterInfo` 是 platform=`bili` / carrier=`pb` / source=`bstar`（格式串 `bili.pb.bstar`），但 **origin 身份仍为 bstar**：`OriginRecord.platform`、`source_media.platform`、`source_danmaku.domain`、`source_author.domain`、`Danmaku.author.id.domain` 均为 `bstar`；`origin.format` 为 `bili.pb.bstar`，扩展前缀为 `bstar.`，权重算法为 `dan_any.bstar.convert`。导出时先把 origins 身份翻回 `bili` 供 bili-pb 识别原生来源；records 与权重信号保持 bstar 身份，跨格式内嵌的 `DanmakuRecord` 中 author.domain 仍是 bstar。

`detect()` 完全委托 `bili-pb`（wire 同构，无法区分 bili 与 bstar；结果仅提示，宿主按平台上下文选择或用 adapter_id 收窄）。可选 `with_media_id()`：web PB 载荷不带请求 oid，注入后绑定 `source_media` 并参与 OriginID 重算。

## 源格式字段 → v3 映射

字段映射全部继承 `bili-pb`（`DanmakuElem` 各字段 → v3 的对应关系见 bili-pb README）。本层只做身份翻译：

| 翻译项 | 导入方向（bili → bstar） | 导出方向（bstar → bili） |
| --- | --- | --- |
| platform | `bili` → `bstar`（origin、identifier、media、扩展 platform） | 仅 origins 翻回 `bili` |
| format | `bili.pb` → `bili.pb.bstar` | `bili.pb.bstar` → `bili.pb` |
| adapter_id | `dan_any.adapter.bili-pb` → `dan_any.adapter.bili-pb-bstar` | 反向 |
| 扩展 payload_type 前缀 | `bili.` → `bstar.` | `bstar.` → `bili.` |
| 权重 algorithm_id | `dan_any.bili.convert` → `dan_any.bstar.convert` | 反向（导出时 signals 保持 bstar，不翻） |
| OriginID | 对 `format=="bili.pb"` 的 bili origin 按 bstar 材料重算，并同步重映射 `OriginLink.origin_id` | 不重算 |
| content_digest | `author.id.domain` 变化后重算 | 不重算（records 不翻译） |

未消费字段：与 `bili-pb` 一致；本层不解析任何源字段。0 字节输入报 `MalformedInput`；委托解码的错误折叠为 `MalformedInput`/`UnsupportedFeature`/`LossyReimportRejected`。

## 扩展载荷字段

继承 bili-pb 全部扩展载荷，仅前缀由 `bili.` 换为 `bstar.`：

| payload_type | 内部键 | 含义 |
| --- | --- | --- |
| `bstar.seg.meta` | `state` / `segment_rules` / `colorful_src` | Reply 级元数据 |
| `bstar.origin_mode` | `mode` / `pool` | 原始 mode/pool，导出前翻回 `bili.origin_mode` 供 bili-pb 回放 |
| `bstar.attr` | `attr` | 原始属性位整数 |
| `bstar.elem` | `like_count` / `action` / `animation` / `extra` / `type` / `dm_from` | 非标准语义行字段 |
| `dan_any.restored_carrier` | `carrier` | 标准内嵌还原载体标记；`dan_any.*` 标准扩展不随 `bili.`/`bstar.` 前缀互换，仅 platform 字段随身份翻译，导出时按 Restored 来源处理 |

扩展版本号均为 1。

## 导出与有损标记

`BiliPbBstarTransformer` 先 `map_batch_export`（只翻 origins 身份），再委托 `BiliPbTransformer` 输出 binpb，最后把产物里的 `dan_any_client` 改写为 bstar transformer 身份（保留原 `data` 迁移提示）。三条路由（原生还原 / 跨格式 `dan_any_ext`(1000) 内嵌 / `dan_any_lossy`(1001)=true 有损）完全由 bili-pb 决定；有损产物重导入抛 `AdapterError::LossyReimportRejected`。产物中 records 与内嵌 `DanmakuRecord` 保持 bstar 身份；带 `dan_any.restored_carrier` 的 Restored 来源保持统一还原身份（无 `source_danmaku`/`source_author`/`dan_any.platform_id`，`origin_id` 按 `restored:<record.id>` / `anonymous` 构造）。byte fidelity=EXACT_BYTE，semantic fidelity 随继承的损失报告为 PARTIAL/EXACT_SEMANTIC。
