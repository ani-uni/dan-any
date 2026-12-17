# ASS adapter / transformer

ASS 字幕与 v3 `DanmakuBundle` 双向转换。导入优先读取内嵌 raw（v3 `;DanAnyV3`、v2 `;RawPb` / 旧 `;Raw`），没有 raw 时解析可见 `Dialogue` / `Comment`；导出生成带碰撞避让的 ASS，并写入 v3 raw 与 v2 兼容 raw。

## 元信息

| 字段 | Adapter | Transformer |
|---|---|---|
| id | `dan_any.adapter.generic-ass` | `dan_any.transformer.generic-ass` |
| platform | `generic` | `generic` |
| carrier | `ass` | `ass` |
| format_string | `generic.ass` | `generic.ass` |

`detect()` 命中条件：UTF-8 文本同时含 `[Script Info]`/`[Events]` 与 `Dialogue:`/`Comment:`。

## 导出

- 记录时间取 `Danmaku.time.position_ms`，文本取 `content.body.Text`；`RichText` 拼接文本块，图片显示为 `[图片]`；`Native` 显示为 `[高级弹幕]`（原始内容由 raw 保留）。
- 颜色取 `appearance.font.color_argb`，字号取 `size_px`，透明度取 `opacity`，粗体取 `bold`；缺省分别用白色、25px、100、样式默认。
- 位置：`SCROLL_RTL`/`SCROLL_LTR` 用 `\move`，`TOP`/`BOTTOM` 用 `\an7\pos`；`UNSPECIFIED` 按滚动处理。
- 布局：按时间排序后为每条弹幕寻找垂直位置；滚动弹幕按“尾巴进屏/头离屏”两个条件判断碰撞，冲突时最多延迟 `max_delay_ms` 起播；仍无位置时输出 `Comment:`，不丢记录。
- 文本转义：`{`/`}` → `\{`/`\}`, 换行 → `\N`, 反斜杠与首尾空格用 U+200B 保护。时间格式 `H:MM:SS.CS`。
- 宽度：默认按 Unicode 宽度估算（ASCII 半 em、CJK/emoji 一 em）；宿主可用 `AssTransformer::with_measure` / `with_options_and_measure` 注入字体测量回调。

## 导入

有 raw 时按以下优先级恢复：

1. `;DanAnyV3:`：zstd/base64 的 v3 `DanmakuBundle`，原样恢复记录 ID、Digest、扩展与附件。
2. `;RawPb:` + `;RawConf:`：v2 `ListDanResponse`；支持 `zstd`/`gzip`/`brotli` 与 `base64`/`base16384`（兼容 v2 拼写 `base18384`）。v2 RGB 颜色补 `0xFF` alpha。
3. `;Raw:`：旧 JSON；带 `extra` 时转成 v2 JSON 交给 `danuni-v2-json`，无 `extra`（biliy）时按 `time/type/fontSizeType/color/content` 直接建记录。

无 raw 时解析可见行：

| ASS 字段 | v3 映射 |
|---|---|
| 事件 Start | `Danmaku.time.position_ms` |
| `\move` 方向 | `SCROLL_RTL` / `SCROLL_LTR` |
| `\pos` + `\an` / y 位置 | `TOP` / `BOTTOM` |
| `\fs` / `Style Fontsize` | `font.size_px` |
| `\c` / `Style PrimaryColour` | `font.color_argb`（BGR→ARGB） |
| `\alpha` / style alpha | `font.opacity` |
| `\b` / style Bold | `font.bold` |
| `Name` | `author.id`（domain=`generic`） |
| 文本 | `content.body.Text`（反转义 `\N`/`\h`/`\{`/`\}`） |

可见行解析的每条记录都带 `generic` 来源与 `ass.raw` 扩展（原始事件行），文件整体进 `attachments`；`byte_fidelity=EXACT_BYTE`、`semantic_fidelity=PARTIAL`，并报告 `source_danmaku`/`send_time` 不可恢复。

## 配置

`AssOptions` 默认：`1920x1080`、SimHei、25px、滚动 8s、固定 4s、底部留白 60px、最大延迟 2000ms、`width_scale=1.0`、写出 raw。
