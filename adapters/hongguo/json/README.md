# hongguo-json adapter

源格式：红果短剧（hongguoduanju.com）弹幕 JSON，两种信封：Web `{"isSuccess":true,"data":{"items":[…],…}}` 与 App `{"code":0,"data":{"data_list":[{"comment":{…}}],…}}`。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.hongguo-json` |
| platform | `hongguo` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `hongguo.json` |

`detect()` 依据：`detect_envelope` 命中 Web（`isSuccess=true` + `data.items` 数组且元素符合 Web item 签名）或 App（`code=0` + `data.data_list` 数组且元素含 `comment`）；空数组时要求容器带官方游标键。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| Web `id` / App `comment_id` | `DanmakuRecord.id`；`source_danmaku.id`；`origin_id_v1` 材料 |
| Web `content` / App `common.content.text` 或 `text` | `content.body.Text`（保留 `[尬笑]` 等表情码） |
| Web `offset_time_ms`（优先）/ `offset_time`×1000；App `expand.offset_time` | `time.position_ms` |
| Web | `PLACEMENT_SCROLL_RTL`（前端硬编码 scroll，不猜其它位置） |
| App `expand.danmaku_position_type` 0/1/2 | `PLACEMENT_SCROLL_RTL` / `BOTTOM` / `TOP`；未知值回退滚动 + `FieldLoss`（社区 2=top/3=bottom 口径不兼容） |
| App `create_timestamp`（Unix 秒） | `send_time`（nanos=0；2000..2100 范围内） |
| App `user_info.user_id`/`id`/`uid`/`encode_user_id`、`creator_id` | `Author.id{domain="hongguo"}` |
| 文件整体字节 | `DanmakuBundle.attachments` 的 BlobAttachment（EXACT_BYTE） |
| 元素序号 / 被跳过条目 | `OriginLink.RecordLocator.Ordinal`；跳过条目原文进 `hongguo.skipped` |

不消费字段：`digg_count`/`stat.digg_count` 只进 `hongguo.signals`，官方无权重公式 → 不发 `WeightSignal`；`DanmakuTextSize`/`Speed`/`Style` 是本地设置或装饰 → 不发 `size_px`/`opacity`/`bold`；Web 前端硬编码白色/scroll/14px/500 字重不是源字段；Web `offset_time_ms+1000` 是渲染偏移，不写入接口原值；空文本弹幕跳过 + `FieldLoss`。媒体编号 `media_id` 由适配器注入，App 缺省时从 `group_id`/`book_id` 等回填。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `hongguo.raw` | 整条原始 item（含未知键，排除 `dan_any`；数字保留 repr），原生导出按此逐字回放 |
| `hongguo.signals` | `digg_count`/`status`/`comment_type`/`playlet_role_type`/`is_repeat_danmaku`/`user_digg`/`user_disagree`/`reply_count` 及 `stat`/`user_info` 原块（含 `stat.digg_count` 提升到顶层） |
| `hongguo.doc` | 信封级元数据：`envelope`/`root_extra`/`root_order`/`data_extra`/`data_order`/`data_list_extras`（只挂首条 origin） |
| `hongguo.skipped` | `{"items":[{"index":N,"item":…}]}`：被跳过条目的原序位与 JSON 值（只挂首条 origin） |
| `dan_any.restored_carrier` | `{"carrier":"dan_any"}`：内嵌还原标记 |

载荷 version 均为 `1U`，`data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出形态：按 `hongguo.doc` 的原信封重建 Web/App JSON，原生 item 以 `hongguo.raw` 为主，仅当 `raw_replay_ok` 判定正文/时间/位置/源 ID/send_time 与标准语义一致时才逐字回放，否则按语义字段重建；App 的 `data_list` 外层键从 doc 合回。
- 三条路由：带 hongguo 来源且无 `dan_any.restored_carrier` → 原生直转（无 `dan_any`）；内嵌还原标记/无来源/跨格式来源 → `Embed`，每条 item 的 `dan_any` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原）；升级产物有损或 `Lossy` 策略 → `dan_any="lossy"`。
- 跨格式嵌入：内嵌记录为权威，item 其余字段仅供来源定位；`"lossy"` 重导入抛 `AdapterError::LossyReimportRejected`，`dan_any` 非字符串按 `MalformedInput` 处理。
- 本模块导出不写根级产物客户端信息键。
