# bili-xml adapter

哔哩哔哩弹幕 XML（`x/v1/dm/list.so` / `comment.bilibili.com/{cid}.xml`），`<i>` 根下含 `<d p="...">正文</d>` 条目。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.bili-xml` |
| platform | `bili` |
| carrier | `xml` |
| format_version | `None` |
| source | `None` |
| format_string() | `bili.xml` |

Transformer：`dan_any.transformer.bili-xml`（`format_string()` 同为 `bili.xml`）。

detect 命中依据：UTF-8 文本含 `<i>` 根且含 `<d ` / `<d>` / `<d\n` 起始（提示性）。解析时先做词法归一化（命名实体解码、裸 `&` 转义、非法字符剔除），修复摘要进 preservation note。

## 源格式字段 → v3 映射

`p` 属性为逗号分隔 6–9 段：

| 源字段 | v3 目标 |
|---|---|
| `p[0]` 出现秒（可 6 位小数） | `time.position_ms`（十进制精确解析、最近毫秒半值远离零；缺失/非法置空 + FieldLoss） |
| `p[1]` mode | 1/2/3 → SCROLL_RTL，4 → BOTTOM，5 → TOP，6 → SCROLL_LTR；7/8/9（高级/代码/BAS）→ `content = Native` + `TAG_ADVANCED`；未知 mode 按滚动处理 + note |
| `p[2]` fontsize | `appearance.font.size_px`（缺失/非法回退 25 + FieldLoss） |
| `p[3]` color（24 位 RGB int） | `font.color_argb = 0xFF000000 \| rgb`（补不透明 alpha；非法/负数回退白 + FieldLoss） |
| `p[4]` ctime（秒） | `send_time = Timestamp{seconds, nanos:0}`；0/空视为未知，不伪造 + FieldLoss |
| `p[5]` pool | 0 → 无 tag，1 → TAG_SUBTITLE，2 → TAG_ADVANCED，3 → TAG_INTERACTIVE；非标值回退无 tag + note |
| `p[6]` midHash | `author.id{domain="bili"}`；空则无作者 |
| `p[7]` dmid | `DanmakuRecord.id` + `source_danmaku.id`；空则生成 |
| `p[8]` weight | `WeightSignal{algorithm_id="dan_any.bili.convert"}`，非负才生成；非法记 FieldLoss |
| `<d>` 正文 | `content.body`（实体解码后；Text 或 Native） |
| `<chatid>` | `source_media.media_id` |
| `<chatserver>`/`<mission>`/`<maxlimit>`/`<state>`/`<real_name>`/`<source>` | `bili.xml.header` 扩展（原文字符串，不进标准语义） |
| `<d dan_any="...">` | 空 → 原生路径；`lossy` → 拒绝重导入；hex → 内嵌记录无损还原 |

明确不映射到标准语义的字段：`mode`/`pool` 原始整数只进 `bili.origin_mode`（导出优先回放）；`bili.command`（互动/创作中心扩展）与 `bili.attr` 位图不属 XML 载体的原生字段，但 transformer 默认跳过携带 `bili.command` 的记录（无法表达为普通 `<d>` 行）；头部六元素仅进 `bili.xml.header`；`p[4]` 之外的墙钟/时区信息不猜测。

## 扩展载荷字段

| payload_type | 内部键与含义 |
|---|---|
| `bili.origin_mode` | `mode` / `pool` 原始整数（导出时与当前语义一致才回放；非标 pool 也在此保留） |
| `bili.xml.header` | `chatserver` / `mission` / `maxlimit` / `state` / `real_name` / `source`（文档级，批内共享） |
| `dan_any.upgrade.tip` | core 归属（`platform="danuni"`）；v1/v2 升级产物 `<danuni>` 的 `{meassage,version,data}` |
| `dan_any.restored_carrier` | 标准恢复载体标记：Restored origin 无 `source_danmaku`/`source_author`/`dan_any.platform_id`，`origin_id` 固定按 `restored:<record.id>` / `anonymous` 构造 |

## 导出与有损标记

Transformer 输出 v2 字段序：`<i><chatserver>chat.bilibili.com</chatserver><chatid>…</chatid><mission>0</mission><maxlimit>{条数}</maxlimit><state>0</state><real_name>0</real_name><source>k-v</source><dan_any client="dan-any" … data="{chatid}" /><d p="秒,模式,字号,颜色,ctime,pool,发送者,dmid,weight"[ dan_any="…"]>正文</d>…</i>`。`p[0]` 按 5 位小数零填充写回；`mode`/`pool` 优先回放 `bili.origin_mode`（Native 要求 mode 为 7/8/9，否则回退 1），`size_px`/`color_argb` 缺省写 25/`0xFFFFFF`，`send_time` 缺失写 `0`（不伪造当前时刻），weight 取首个匹配 `WeightSignal` 否则写 0；`skip_command`（默认 true）跳过携带 `bili.command` 的记录。

导出按 Native > Restored > Foreign 选择主来源。`dan_any` 字段（`<d>` 属性）：原生 bili 来源（`platform="bili"` 且 `format` 为 `bili.xml` / `bili.pb`）直接还原、不写载体；带 `dan_any.restored_carrier` 的 Restored 来源及 command/up 等外部来源按统一策略处理，`Embed` 写 `hex(DanmakuRecord)`、`Lossy` 写 `"lossy"`、`Pure` 省略（重导入经 `content_digest` 复核无损还原并构造统一 Restored origin：无外层平台身份、`origin_id` 按 `restored:<record.id>` / `anonymous` 构造）；v1/v2 升级产物且运行时检出有损强制写 `"lossy"`。重导入遇到 `dan_any="lossy"` 抛 `AdapterError::LossyReimportRejected`。文档级 `<dan_any … />` 仅作产物客户端信息注记。原始 XML 字节整块进 `BlobAttachment`（EXACT_BYTE），记录级 `ByteRange` 定位。
