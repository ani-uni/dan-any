# script-convert plugin

独立可选的简繁字形转换插件：对 `DanmakuBundle` 中的 `Text` 与 `RichText` 文本块做繁简转换，不修改输入；`Native` 与未变化的记录保持原样。

API：`convert_text(text, config) -> String`、`apply_script_convert(batch, config) -> ScriptConvertOutcome`。`run_plugin` 支持 `method="apply"`，输入为 `DanmakuBundle`，配置为 `ScriptConvertConfig`，报告为 `ScriptConvertReport`。

## 转换规则

- `SCRIPT_CONVERT_UNSPECIFIED`：无操作，`converted_count = 0`。
- `SCRIPT_CONVERT_TO_SIMPLIFIED`：先按顺序应用 `custom_entries`，再做繁→简单字映射。
- `SCRIPT_CONVERT_TO_TRADITIONAL`：先按顺序应用 `custom_entries`，再做简→繁单字映射。
- `custom_entries` 为宿主提供的高频短语与覆盖项（如 `視頻→视频`、`軟件→软件`、`滑鼠→鼠标`、`記憶體→内存`），在逐字映射之前执行。
- 内置字表按 GB2312 简体范围筛选 OpenCC 单字映射：主表 `TRAD`/`SIMP` 严格一一对应（约 2,400 对），另附一字多繁的变体表用于繁→简。

仅文本确实变化的记录会重算 `content_digest`；`converted_count` 统计文本变化的记录数。`algorithm_id` 为 `dan_any.plugin.script-convert`，版本为 `1`。
