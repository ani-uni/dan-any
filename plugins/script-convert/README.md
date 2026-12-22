# script-convert plugin

独立可选的简繁字形转换插件：对 `DanmakuBundle` 中的 `Text` 与 `RichText` 文本块做繁简转换，不修改输入；`Native` 与未变化的记录保持原样。

API：`convert_text(text, config) -> String`、`apply_script_convert(batch, config) -> ScriptConvertOutcome`。`run_plugin` 支持 `method="apply"`，输入为 `DanmakuBundle`，配置为 `ScriptConvertConfig`，报告为 `ScriptConvertReport`。

## 转换规则

- `SCRIPT_CONVERT_UNSPECIFIED`：无操作，`converted_count = 0`。
- `SCRIPT_CONVERT_TO_SIMPLIFIED`：单次扫描，优先 `custom_entries`，其次繁→简词条表，最后繁→简单字映射。
- `SCRIPT_CONVERT_TO_TRADITIONAL`：单次扫描，优先 `custom_entries`，其次简→繁词条表，最后简→繁单字映射。
- 词条表按首字建索引、按长度降序做最长匹配，替换结果不再重扫：`custom_entries` 始终优先于内置词条与字表，避免覆盖后的结果被二次改写。
- 内置字表按 GB2312 简体字范围筛选 OpenCC 单字映射：主表 `TRAD`/`SIMP` 严格一一对应（约 2,400 对），另附一字多繁的变体表用于繁→简。
- 内置词条表 `s2t_phrases`（1,396 条）与 `t2s_phrases`（222 条）覆盖一字多繁消歧（如 `家里→家裡`、`公里→公里`、`头发→頭髮`、`出发→出發`、`干净→乾淨`、`干嘛→幹嘛`、`只有→只有`、`一只→一隻`）与陆台港高频影视/技术/弹幕词汇（如 `软件→軟件`、`视频→視頻`、`内存→記憶體`、`鼠标→滑鼠`、`屏幕→螢幕`、`缓存→快取`、`資料→数据`），仅在结果不同于逐字映射时收录。

仅文本确实变化的记录会重算 `content_digest`；`converted_count` 统计文本变化的记录数。`algorithm_id` 为 `dan_any.plugin.script-convert`，版本为 `1`。
