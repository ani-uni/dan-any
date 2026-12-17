# ddplay-json adapter

源格式：DanDanPlay（弹弹play）注释弹幕 JSON，`{"count":N,"comments":[{"cid":..,"p":"时间,模式,颜色,UID","m":"正文"}]}`（官方 p 为 4 段）。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.ddplay-json` |
| platform | `ddplay` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `ddplay.json` |

`detect()` 依据：JSON 根为对象且 `comments` 是数组（提示性，解析仍可能失败）。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `comments[i].cid`（number/string） | `DanmakuRecord.id`；`source_danmaku.id`；`origin_id_v1` 的 danmaku_id |
| `comments[i].m` | `content.body.Text`（mode 7/8/9 → `Native` + `TAG_ADVANCED`） |
| `p[0]` 出现时间（秒） | `time.position_ms`（十进制精确解析、最近毫秒半值远离零） |
| `p[1]` 模式 1/2/3、4、5、6、7/8/9 | `PLACEMENT_SCROLL_RTL` / `BOTTOM` / `TOP` / `SCROLL_LTR`；7/8/9 → Native+Advanced；原始值进 `ddplay.origin_mode` |
| `p[2]` 颜色（0xRRGGBB 十进制） | `appearance.font.color_argb` |
| `p[3]` 用户 ID（字符串） | `Author.id{domain="ddplay"}`；原值进 `ddplay.extra`；空 → `anonymous` |
| `count` | 不进语义；与条数不一致仅记 note；原始字节附件兜底 |
| 根 `danuni` tip（`meassage`/`version`/`data`） | `dan_any.upgrade.tip` 扩展 + note |
| 根 `dan_any` | 仅 note 注记（v3 产物标记，与升级标记分键） |
| 文件整体字节 | `DanmakuBundle.attachments` 的 BlobAttachment（EXACT_BYTE） |
| 元素序号 | `OriginLink` 的 `RecordLocator.Ordinal` |

不消费字段：`p[4]` 及之后的非官方多余段（不作语义解释，保留原始字节）；`dan_any` 内嵌载体走反向还原；格式本身无字号/发送时间/weight 字段——按 v2 默认语义 `size_px` 取 25、`send_time` 不伪造、不发 `WeightSignal`。空文本弹幕跳过并记 `FieldLoss`。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `ddplay.origin_mode` | `{"mode":M}`：p[1] 原始模式值（保留 6/7/8/9 等折叠前语义） |
| `ddplay.extra` | `{"cid":…,"uid":"..."}`：原始 cid 与 uid（导出优先回放） |
| `dan_any.upgrade.tip`（platform=`danuni`） | v2 升级提示：`meassage`（原文拼写）/`version`/`data` |

以上载荷 version 均为 `1U`，`data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出形态：`{"dan_any":{client,impl,version,transformer,transformer_version,data},"count":N,"comments":[{"cid":C,"p":"秒,模式,颜色,UID","m":正文[,"dan_any":"…"]}]}`；p 恒 4 段，模式/颜色/uid 优先用扩展原值还原。
- `dan_any` 根键是 v3 产物客户端信息（结构化六字段，`data` 为 episodeId）；`danuni` 键只承载 v1/v2 升级 tip，两者不混用。
- 每条 `comment.dan_any`：带 ddplay 原生来源直接还原、无字段；来源标记为升级产物且运行时检出有损时写 `"lossy"`。无来源记录按转换器模式：`Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原），`Lossy` 写 `"lossy"`。
- 跨格式嵌入：`Embed` 时记录 id/语义/digest 全取内嵌值，p/cid/uid 仅作来源定位；`"lossy"` 产物重导入被 `AdapterError::LossyReimportRejected` 拒绝。
