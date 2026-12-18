# tucao-xml adapter

吐槽弹幕网（www.tucao.my）弹幕 XML：`<?xml version="1.0" encoding="utf-8"?><i><d p='秒,mode,字号,RGB十进制,发送Unix秒'>正文</d>...</i>`（`/index.php?m=mukio&c=index&a=init&playerID=...`，`p` 恒 5 段，单引号 + LF；`<i></i>` / `<i/>` 空池）。

## 元信息字段

| 字段 | 值 |
| --- | --- |
| `AdapterInfo.id` | `dan_any.adapter.tucao-xml`（源码常量 `TUCAO_XML_ID`） |
| `platform` | `tucao` |
| `carrier` | `xml` |
| `format_version` | `None` |
| `source` | `None` |
| `format_string()` | `tucao.xml` |

`detect()` 依据：UTF-8 文本含 `<i>` 且有 `<d ` / `<d>` / `<d\n` 或空池形式（`<i></i>`、`<i/>`、`<i />`），并显式排除 bilibili 的 `<chatserver>` / `<chatid>` 头部。

## 源格式字段 → v3 映射

| 源字段 | 形态 | v3 目标 |
| --- | --- | --- |
| `p[0]` | 秒（≤1 位小数） | `time.position_ms`（十进制精确 ×1000）；非法置空 + FieldLoss |
| `p[1]` | mode 0–7 | `appearance.placement`：0/1→SCROLL_RTL、2/5→TOP、3/4→BOTTOM、6→SCROLL_LTR、7→UNSPECIFIED（且正文走 Native + `TAG_ADVANCED`）；其它→SCROLL_RTL + FieldLoss |
| `p[2]` | 逻辑字号 | `font.size_px`；缺失/非正/越界置空 + FieldLoss |
| `p[3]` | 十进制 `0xRRGGBB` | `font.color_argb`（补 FF alpha）；非法置空 + FieldLoss |
| `p[4]` | Unix 秒 | `send_time`（nanos=0）；0/非法不置 |
| `d` 文本节点 | 正文原样（实体解码、不 trim） | `content.body`（Text，或 mode=7 的 Native） |
| `<i>` 文档根 | playerID（调用方注入）+ 原始条数 | 无标准字段，进 `tucao.doc` |

不消费字段：格式没有单条 ID、作者 ID、点赞与透明度——`record.id` 由 Provider 生成、不伪造 `author`/`WeightSignal`/`opacity`/`bold`；空正文跳过 + FieldLoss；`p` 原串原样进 `tucao.raw`。mode 2/3（官网 Web）与 4/5/6/7（官方 APK）是两套口径，本适配器取并集；跨生态歧义只汇总进批级 note，`p` 原值保留。

## 扩展载荷字段

| payload_type 常量 | 值 | 内部键含义 |
| --- | --- | --- |
| `TUCAO_EXT_RAW` | `tucao.raw` | `p`：整条原始 5 段串（含 >5 的额外段），原生导出优先回放 |
| `TUCAO_EXT_DOC` | `tucao.doc` | `player_id`（媒体标识）、`raw_count`（原始行数） |
| `@dan_any.RESTORED_CARRIER_EXT_TYPE` | `dan_any.restored_carrier` | `{"carrier":"dan_any"}`，标记语义来自 `dan_any` 内嵌还原 |

载体属性为 `dan_any`（`TUCAO_DAN_ANY_FIELD`），有损标记 `lossy`（`TUCAO_LOSSY_FLAG`）。

## 导出与有损标记

输出：与站点字节布局一致的 XML（`<?xml version="1.0" encoding="utf-8"?><i>` + 可选文档级 `<dan_any .../>` + 每行 `<d p='...' [dan_any='...']>正文</d>\n`，末尾 `</i>`）。

- 原生路径：`raw_replay_ok` 逐字段核对 `p` 与时间/placement/字号/颜色/发送时间；一致才回放原始 `p`（含额外段），不一致则按标准语义重新生成（不忽略编辑）。原生行不写 `dan_any`；升级有损例外写 `"lossy"`；内嵌还原行按策略写载体。
- 跨格式/无来源：`TucaoXmlTransformer` 默认 `Embed`，写 `dan_any=hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原）；`Lossy` 模式写 `"lossy"`。
- `dan_any="lossy"` 重导入抛 `LossyReimportRejected`；损坏载体抛 `MalformedInput`。
- 原始字节整块内嵌 BlobAttachment（`EXACT_BYTE`）；每条 `<d>` 用 `ByteRange`（offset/length）定位。
- 正文 XML 转义 `& < >`、属性额外转义引号；字号缺省 25、颜色缺省 `0xFFFFFF`（`TUCAO_DEFAULT_SIZE` / `TUCAO_DEFAULT_COLOR`）。
