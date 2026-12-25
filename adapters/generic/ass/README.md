# ASS adapter / transformer

ASS 字幕与 v3 `DanmakuBundle` 双向转换。导入优先读取内嵌 raw（v3 `;DanAnyV3`、v2 `;RawPb` / 旧 `;Raw`），没有 raw 时解析可见 `Dialogue` / `Comment`；导出生成带碰撞避让的 ASS，并写入 v3 raw 与 v2 兼容 raw。

## 元信息

| 字段 | Adapter | Transformer |
|---|---|---|
| id | `dan_any.adapter.generic-ass` | `dan_any.transformer.generic-ass` |
| platform | `generic` | `generic` |
| carrier | `ass` | `ass` |
| format_string | `generic.ass` | `generic.ass` |

`detect()` 命中条件：UTF-8 文本同时含 `[Script Info]` / `[V4 Styles]` / `[V4+ Styles]` / `[Events]` 与 `Dialogue:` / `Comment:`。

## 导出

- 记录时间取 `Danmaku.time.position_ms`，文本取 `content.body.Text`；`RichText` 拼接文本块，图片显示为 `[图片]`；`Native` 显示为 `[高级弹幕]`（原始内容由 raw 保留）。
- 颜色取 `appearance.font.color_argb`，字号按 `font_size_mode` 解析（默认仅在 `size_px` 缺失时回退 `base_font_size`，可选 `OVERRIDE` 强制统一或 `SCALE` 以 25px 为基准等比缩放），透明度与粗体默认在记录缺失时回退到配置项（可用 `override_opacity` / `override_bold` 强制覆盖）。
- 位置：`SCROLL_RTL`/`SCROLL_LTR` 用 `\an7\move`，`TOP` 用 `\an8\pos`（水平居中、顶对齐），`BOTTOM` 用 `\an2\pos`（水平居中、底对齐）；`UNSPECIFIED` 按滚动处理。
- 布局：按时间排序后在独立层（`SCROLL_RTL` / `SCROLL_LTR` / 固定 `TOP`+`BOTTOM`）分别寻找垂直位置；滚动弹幕受 `scroll_area`（从顶部起的画布占比）与 `bottom_reserve_px` 共同约束，顶部弹幕受 `top_area`（默认与 `scroll_area` 相同）约束，底部弹幕不受比例限制，从字幕保护区上沿（`play_res_y - bottom_reserve_px`）向上堆叠且不超过最低的顶部弹幕（`bottom_ignore_reserve=true` 时可贴到画布底边）；滚动按“尾巴进屏/头离屏”两个条件判断碰撞，并计入描边宽度、`line_gap`（顶部外留白与相邻轨道垂直间距）与 `side_margin`（滚动同轨水平防贴合间隔）；冲突时最多延迟 `max_delay_ms` 起播；仍无位置时默认输出 `Comment:`（`drop_overflow=true` 时跳过）。
- 样式与覆盖标签：`[V4+ Styles]` 的 `PrimaryColour` / `SecondaryColour` / `OutlineColour` / `BackColour` 同步写入 `opacity` 对应的 alpha，`Outline` / `Shadow` 支持最多 3 位小数并去尾零；事件行仅在记录透明度或粗体与样式不同时输出 `\alpha` / `\b`。
- 文本转义：`{`/`}` → `\{`/`\}`, 换行 → `\N`, 反斜杠与首尾空格用 U+200B 保护。时间格式 `H:MM:SS.CS`。
- 输入清理：字体名中的 `,` / `\r` / `\n` 替换为空格并去除首尾空白，清理后为空时回退 `SimHei`；对话文本中的 ASCII 控制字符（`0x00..=0x1F`、`0x7F`，换行仍按 `\N` 处理）替换为空格，清理后为空白则跳过该条记录。
- 宽度：默认按 Unicode 宽度估算（ASCII 半 em、CJK/emoji 一 em）；宿主可用 `AssTransformer::with_measure` / `with_options_and_measure` 注入字体测量回调。

## 导入

有 raw 时按以下优先级恢复：

1. `;DanAnyV3:`：zstd/base64 的 v3 `DanmakuBundle`，原样恢复记录 ID、Digest、扩展与附件。
2. `;RawPb:` + `;RawConf:`：v2 `ListDanResponse`；支持 `zstd`/`gzip`/`brotli` 与 `base64`/`base16384`（兼容 v2 拼写 `base18384`）。v2 RGB 颜色补 `0xFF` alpha。
3. `;Raw:`：旧 JSON；带 `extra` 时转成 v2 JSON 交给 `danuni-v2-json`，无 `extra`（biliy）时按 `time/type/fontSizeType/color/content` 直接建记录。

无 raw 时解析可见行（兼容 ASS v4+ `[V4+ Styles]` 与 SSA v4 `[V4 Styles]`、`AlphaLevel` 及十进制/十六进制颜色）：

| ASS 字段 | v3 映射 |
|---|---|
| 事件 Start | `Danmaku.time.position_ms` |
| `\move` 方向 | `SCROLL_RTL` / `SCROLL_LTR` |
| `\pos` + `\an` / `\a` / y 位置 | `TOP` / `BOTTOM`（`\a` 按 SSA 规则映射为标准 `\an`） |
| `\fs` / `Style Fontsize` | `font.size_px` |
| `\c` / `Style PrimaryColour` | `font.color_argb`（BGR→ARGB；`\t(...)` 动画块内标签不覆盖首段初始样式） |
| `\alpha` / style alpha / `AlphaLevel` | `font.opacity` |
| `\b` / style Bold | `font.bold` |
| `\r[Style]` | 样式重置为目标或基础 Style |
| `\pN` 绘图模式 | `p >= 1` 期间矢量坐标文本被忽略；纯绘图事件跳过 |
| `Name` | `author.id`（domain=`generic`） |
| 文本 | `content.body.Text`（`\N` 恒为换行；`\n` 仅在 `WrapStyle=2` 或 `\q2` 时转换行，否则转空格；反转义 `\h`/`\{`/`\}`） |

可见行解析的每条记录都带 `generic` 来源与 `ass.raw` 扩展（原始事件行），文件整体进 `attachments`；`byte_fidelity=EXACT_BYTE`、`semantic_fidelity=PARTIAL`，并报告 `source_danmaku`/`send_time` 不可恢复。

## 配置

通过 `dan_any.v3.AssOptions`（`proto/dan_any/v3/ass.proto`，全部字段 `optional`，未设置即沿用默认）按次传入，支持 ABI / JS / WASM（`client.export` / `client.convert` / 子路径 `exportBytes`）与 CLI（`--config` / `--param`）：

| 字段 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `play_res_x` / `play_res_y` | `int32` | `1920` / `1080` | 画布分辨率 |
| `font_name` | `string` | `"SimHei"` | 字体名 |
| `base_font_size` | `uint32` | `25` | 基准字号（px） |
| `font_size_mode` | `AssFontSizeMode` | `FALLBACK` | `FALLBACK`（仅记录缺失时回退）/ `OVERRIDE`（全部强制使用 `base_font_size`）/ `SCALE`（按 `base_font_size / 25` 等比缩放） |
| `bold` / `override_bold` | `bool` | `false` / `false` | 默认粗体；`override_bold=true` 时忽略记录粗体 |
| `opacity` / `override_opacity` | `uint32` / `bool` | `100` / `false` | 默认不透明度（`0..=100`，`0` 全透明），同步写入样式 alpha；`override_opacity=true` 时忽略记录透明度 |
| `outline` / `shadow` | `double` | `2.0` / `0.0` | 描边与阴影宽度（支持小数，输出保留最多 3 位小数去尾零） |
| `bottom_reserve_px` | `int32` | `60` | 底部字幕保护区高度（px），约束滚动与顶部弹幕；底部弹幕默认位于保护区上沿 |
| `scroll_area` | `double` | `1.0` | 滚动弹幕可用高度占画布比例（`(0, 1]`，从顶部起算） |
| `top_area` | `double` | 同 `scroll_area` | 顶部弹幕可用高度占画布比例（`(0, 1]`，从顶部起算；未设置时沿用 `scroll_area`） |
| `bottom_ignore_reserve` | `bool` | `false` | 底部弹幕忽略 `bottom_reserve_px` 字幕保护区，贴到画布底边 |
| `scroll_time_ms` / `fix_time_ms` | `uint32` | `8000` / `4000` | 滚动 / 顶底固定弹幕时长（ms） |
| `line_gap` | `double` | `0.0` | 顶部外留白与相邻轨道垂直间距（px）；底部弹幕贴字幕保护区上沿或画布底边，不额外留白 |
| `side_margin` | `double` | `0.0` | 滚动同轨水平防贴合间距（px） |
| `width_scale` | `double` | `1.0` | 内置宽度估算缩放因子 |
| `max_delay_ms` | `uint32` | `2000` | 轨道满时最大起播延迟（`0` 表示不延迟） |
| `drop_overflow` | `bool` | `false` | 溢出时跳过弹幕（`false` 时写 `Comment:`） |
| `include_raw` | `bool` | `true` | 是否在 Events 后附加 `;DanAnyV3:` 与 `;RawPb:` 注释 |
| `reference_height` | `uint32` | 未设置 | 基准画布高度；设置且大于 0 时按 `play_res_y / reference_height` 缩放 `base_font_size`（四舍五入，最小 1）、`outline` / `shadow` / `line_gap` / `side_margin`（保留 3 位小数，最小 0）与 `bottom_reserve_px`（四舍五入，最小 0）；`0` 等同未设置 |
