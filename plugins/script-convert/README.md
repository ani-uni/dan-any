# script-convert plugin

独立可选的简繁字形转换插件：对 `DanmakuBundle` 中的 `Text` 与 `RichText` 文本块做繁简转换，不修改输入；`Native` 与未变化的记录保持原样。

API：`convert_text(text, config) -> String`、`apply_script_convert(batch, config) -> ScriptConvertOutcome`。`run_plugin` 支持 `method="apply"`，输入为 `DanmakuBundle`，配置为 `ScriptConvertConfig`，报告为 `ScriptConvertReport`。

## 转换规则

- `SCRIPT_CONVERT_UNSPECIFIED`：无操作，`converted_count = 0`。
- `SCRIPT_CONVERT_TO_SIMPLIFIED`：单次扫描，优先 `custom_entries`，其次繁→简正字消歧词表（开启 `regional: true` 时并入地区术语词表），最后繁→简单字映射。
- `SCRIPT_CONVERT_TO_TRADITIONAL`：单次扫描，优先 `custom_entries`，其次简→繁正字消歧词表（开启 `regional: true` 时并入地区术语词表），最后简→繁单字映射。
- 词条表按首字建索引、按长度降序做最长匹配，替换结果不再重扫：`custom_entries` 始终优先于内置词条与字表，避免覆盖后的结果被二次改写。
- 单字主表按 OpenCC 标准 `STCharacters + TWVariants`（2,741 字）与 `TSCharacters + TWVariantsRev`（2,972 字）BMP 全覆盖去重构建，懒初始化；默认仅做标准字形与一简多繁正字消歧（如 `里→裡`、`家里→家裡`、`公里→公里`、`头发→頭髮`、`出发→出發`、`干净→乾淨`、`干嘛→幹嘛`、`只有→只有`、`一只→一隻`、`記憶體→记忆体`）。
- 地区术语互译（如 `内存↔記憶體`、`鼠标↔滑鼠`、`软件↔軟體`、`屏幕↔螢幕`、`方便面↔泡麵`、`缓存↔快取`）作为可选词表，默认关闭，传入 `regional: true` 启用。

仅文本确实变化的记录会重算 `content_digest`；`converted_count` 统计文本变化的记录数。`algorithm_id` 为 `dan_any.plugin.script-convert`，版本为 `1`。
