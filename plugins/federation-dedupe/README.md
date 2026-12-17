# federation-dedupe

跨实例弹幕缓存去重插件。读取 `DanmakuBundle` 与 `FederationDedupeConfig`，按 `method = "dedupe"` 调用 `run_plugin`：自身实例来源的记录原样保留，外部实例来源的记录按合法 `content_digest`（sha256 / 32 字节）判重，首次保留、后续删除并把来源关联并入保留记录；无合法摘要的外部记录原样保留。结果写入 `PluginResponse.batch` 与 `PluginResponse.report`（`FederationDedupeReport`）。
