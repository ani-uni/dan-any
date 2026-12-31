# native-downgrade plugin

高级弹幕降级插件：按记录关联来源的 `OriginRecord.platform` 自动分发到已注入的各适配器降级函数，把 `content.body = native` 的高级弹幕投影为纯文本（`TEXT`）或有限富文本（`RICH_TEXT`）。

本插件不直接依赖任何适配器包；调用方可以按需注入单个/部分适配器（利于 tree-shaking），也可以直接注入 `adapters/all` 提供的总打包降级表。

## 降级规则

- 仅处理 `content.body` 为 `native` 的记录；普通 `text` / `rich_text` 记录原样透传。
- 降级成功：
  - `TEXT`（默认）：各文字块按 `\n` 拼接写入 `content.text`，保留原 `appearance.font`。
  - `RICH_TEXT`：文字块写入 `content.rich_text`（多块间插入 `\n` 文本块），并把载荷提取出的 `size_px` / `color_argb` / `opacity` / `bold` 合并进 `appearance.font`。
  - `appearance.placement` 统一置为 `PLACEMENT_SCROLL_RTL`。
  - `classification.tags` 保留 `TAG_ADVANCED` 并追加 `TAG_DOWNGRADED`。
  - 重新计算 `content_digest`。
- 载荷无法解释出可展示文字：
  - `DROP`（默认）：丢弃该记录，并同步清理 `origin_links` / `origins` / `attachments`（全部丢弃或按引用清理）/ `weight_signals` / `relations` / `merge_groups` 中的引用。
  - `RAW_TEXT`：若原始载荷为可打印 UTF-8 文本（拒绝非法 UTF-8、空白串及非空白 C0/C1/DEL 控制字符），按原文本降级；否则仍丢弃。
- 来源平台未注入降级函数时原样保留记录并记为 `UNSUPPORTED`；不在 `apply_platforms` 过滤列表内时原样保留并记为 `KEPT`。

> 说明：WASM 组合包 `@ani-uni/dan-any` 预注入了全部内置适配器的降级函数，其子路径上的 `registerDowngrade` / `registerDowngraders` / `clearDowngrades` 为对齐签名的空操作；在 WASM 侧按平台限制范围请通过 `NativeDowngradeConfig.apply_platforms` 配置。JS 包 `@dan-uni/dan-any` 中 `DanAnyClient` 按实例隔离已注册适配器的降级表，不共享全局可变状态。

## 字段表

`proto/dan_any/v3/native_downgrade.proto`：

| 消息 | 字段 | 含义 |
|---|---|---|
| `NativeDowngradeConfig` | `target` | `TEXT`（默认）或 `RICH_TEXT` |
| | `on_unparseable` | `DROP`（默认）或 `RAW_TEXT` |
| | `apply_platforms` | 仅处理指定平台；空数组表示全部已注入平台 |
| `NativeDowngradeEntry` | `record_id` / `platform` / `outcome` | 单条 native 记录的处置结果（`DOWNGRADED` / `RAW_TEXT` / `DROPPED` / `UNSUPPORTED` / `KEPT`） |
| `NativeDowngradeReport` | `entries` / `native_count` / `downgraded_count` / `dropped_count` / `raw_text_count` / `unsupported_count` / `kept_count` | 批次汇总统计 |

## 内置支持降级的平台

| 平台 | 载荷解释规则 | `RICH_TEXT` 额外提取字段 |
|---|---|---|
| `bili` | mode 7 JSON 数组取 `[4]`；mode 9 BAS 提取全部 `def text` 的 `content`；`bili.command` 取卡片文案；mode 8 JS 代码返回无可展示文字 | mode 7 `[2]` 起始透明度→`opacity`；BAS 绝对像素 `fontSize`→`size_px`、`color`→`color_argb`、`alpha`→`opacity`、`bold`→`bold` |
| `artplayer` | 高级样式弹幕正文原文 | `artplayer.style` 扩展里的 CSS `fontSize` / `color` / `fontWeight` / `opacity` |
| `iqiyi` / `mgtv` / `youku` / `dongmanguo` / `danuni` / `tucao` / `ddplay` | 载荷即用户文字原文（按 UTF-8 解码，非空） | 沿用记录已有 `appearance.font` |

## Lite 降级

JS/WASM 的 `./lite/plugins/native-downgrade` 子路径共享同一纯文本降级实现，不加载 Full。JS 可使用 `client.use(component)` 注册，随后调用 `client.plugin("native-downgrade", "apply", {}, records)`，或直接调用子路径的 `nativeDowngradeLiteSync(records, options)`。Bili PB、BStar PB、XML 和 UP JSON 在读取时保留 mode 7/8/9 标志；插件仅处理这些标志，不猜测普通弹幕的内容。mode 7 取数组第 5 项，mode 9 提取 BAS 文本块并按换行拼接，mode 8 及无法提取的载荷默认丢弃。支持 `policy: "off"` 明确保留原始载荷，或 `policy: "raw_text"` 仅保留安全的非结构化 mode 7 文本；不会输出未知高级 JSON 或脚本。Lite 不支持富文本目标。

Lite 的 `applyPlatforms` 按 Bili/BStar 家族过滤：空数组或包含 `bili` / `bstar` 任意一个即选择整个家族，不支持区分两个平台；其他平台过滤条件保留记录不变。未带原生 mode 标志的记录不参与统计；多个原生 mode 标志同时设置视为畸形载荷，默认计入 `droppedCount` 并丢弃；`unsupportedCount` 预留给未来支持的平台，目前为零。
