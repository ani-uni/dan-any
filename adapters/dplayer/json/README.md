# dplayer-json adapter

源格式：DPlayer 弹幕 JSON，`{"code":0,"data":[[time秒,type,color,author,text],…]}`（DPlayer 服务端 API / 本地导出，五元组数组）。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.dplayer-json` |
| platform | `dplayer` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `dplayer.json` |

`detect()` 依据：JSON 根为对象、`data` 为数组、无 `comments` 键（避开 ddplay），且首元素为数组（空数组也接受）；`code` 有效性在导入时检查。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| 根 `code` | 仅闸门：非 0 → `MalformedInput`（官方 api.js 判 `code!==0`）；本地导出可省略 |
| `data[i][0]` time（秒，浮点） | `time.position_ms`（十进制原文精确解析、最近毫秒半值远离零） |
| `data[i][1]` type 0/1/2 | `PLACEMENT_SCROLL_RTL` / `TOP` / `BOTTOM`；原始值进 `dplayer.extra` |
| `data[i][1]` 其它 type | 按滚动处理 + `FieldLoss`，原值进 `dplayer.extra` |
| `data[i][2]` color（0xRRGGBB 十进制） | `appearance.font.color_argb`；`0`/缺失/越界 → `0xffffff`（官方 draw 行为） |
| `data[i][3]` author | `Author.id{domain="dplayer"}`（空 → `anonymous`），原值进 `dplayer.extra` |
| `data[i][4]` text | `content.body.Text`；空文本跳过 + `FieldLoss` |
| `data[i][5]`（第 6 段） | dan-any 内嵌载体：`"lossy"` / `hex(DanmakuRecord)`；第 7 段起不作语义解释 |
| 根 `danuni` tip（`meassage`/`version`/`data`） | `dan_any.upgrade.tip` 扩展 + note |
| 根 `dan_any` | 仅 note 注记（v3 产物标记） |
| 文件整体字节 | `DanmakuBundle.attachments` 的 BlobAttachment（EXACT_BYTE） |
| 元素序号 | `OriginLink` 的 `RecordLocator.Ordinal`（参与 `origin_id_v1`） |

不消费字段：字号与发送时间（DPlayer 字号由 CSS 决定、格式无发送时间字段——不发 `size_px`、不伪造 `send_time`）、weight（不发 `WeightSignal`）、第 7 段及之后的多余数据。无平台稳定弹幕 ID，记录 id 由 `RecordIdProvider` 生成。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `dplayer.extra` | `{"type":N,"author":"..."}`：原始 type 与 author 值（导出优先回放，且需与当前 placement 一致） |
| `dan_any.upgrade.tip`（platform=`danuni`） | v2 升级提示：`meassage`（原文拼写）/`version`/`data` |

载荷 version 均为 `1U`，`data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出形态：`{"dan_any":{client,impl,version,transformer,transformer_version,data},"code":0,"data":[[秒,type,color,author,text][,"dan_any"]]}`；type/author 优先取 `dplayer.extra` 原值，color 写十进制整数，秒值保留最短十进制原文。
- `dan_any` 根键是 v3 产物客户端信息（`data` 为 playerID）；`danuni` 键只承载升级 tip。
- 每条第 6 段：带 dplayer 来源直接还原、无载体；来源为升级产物且运行时有损时写 `"lossy"`。无来源记录：`Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原），`Lossy` 写 `"lossy"`。
- 跨格式嵌入：内嵌记录为权威（id/语义/digest 取内嵌值），前五段仅作来源定位；`"lossy"` 产物重导入抛 `AdapterError::LossyReimportRejected`。
- 格式边界：`TAG_ADVANCED`/Native 内容按文本原样发；`send_time` 与 `size_px` 不进导出。
