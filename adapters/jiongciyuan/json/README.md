# jiongciyuan-json adapter

源格式：囧次元弹幕 JSON（官方 App `GET {server}/app/danmu?vid=<媒体ID>&play=<线路>&part=<集号>&start_time_point=<起毫秒>&end_time_point=<止毫秒>`；Web 通道另带 `limit`/`page`，响应均为明文 JSON）：

```json
{"code":200,"message":"success","data":{"total":2,"items":[
  {"id":1,"uid":1001,"time_point":8040,"content":"{\"content\":\"文本\",\"color\":4294967295,\"type\":0}"},
  {"id":2,"uid":0,"time_point":9000,"content":"{\"content\":\"顶部\",\"color\":4278190335,\"type\":2}"}
]}}
```

Web 侧（`jocy-web` / `go-jocy`）对 `/app/danmu` 的响应不再二次解密；请求头带时间签名 `s`/`t` 与登录 `x-token`（`s = md5("jocy&" + t + "&" + 随机串) + "." + 反转随机串`）。App 侧使用客户端 `APPID`/`ts`/`Authentication`/`x-version`/`tcs`/`nonce`/`X-Token` 请求头，按 60 秒窗口逐片拉取（`start_time_point`/`end_time_point` 为毫秒）。签名/登录/抓取均在适配器外完成。

也接受经最多 4 层 `.data` 对象包裹后的 `{data:{total, items}}`、裸 `{total, items}` 页对象与裸 items 数组；根级 `code`/`message` 仅作为官方信封判定材料。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.jiongciyuan-json` |
| platform | `jiongciyuan` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `jiongciyuan.json` |

Transformer：`dan_any.transformer.jiongciyuan-json`（`format_string()` 同为 `jiongciyuan.json`）。

`detect()` 依据：根为含合法 item（同时有 `time_point` 与字符串 `content`）的非空数组；或根/最多 4 层 `.data` 对象含 `items` 数组且至少一条 item 合法；空 `items` 仅在带 `code`、`message` 与 `total` 的官方信封下命中。

## 源格式字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `items[i]` | 依次导入；记录定位 `RecordLocator.Ordinal` 为输入数组下标；非对象元素跳过并记 `FieldLoss` |
| `time_point`（毫秒整数，number 或数字字符串） | `time.position_ms`（整数直取；负数/小数/超 uint32 上限/缺失跳过该条并记 `FieldLoss`） |
| `id`（number 或 string） | 平台弹幕 ID（按 JSON 数字原文/字符串文本作身份）：写入 `DanmakuRecord.id`、`source_danmaku.id`、`origin_id_v1` 的 `danmaku_id`、`dan_any.platform_id`；空/缺失时记录 id 由 `RecordIdProvider` 生成，origin 材料退化用语义内容摘要 + 同摘要出现次序（`digest:<hex>:<occ>`），不写 `source_danmaku`/`dan_any.platform_id`；类型非法记 `FieldLoss`。适配器内不做重复 ID 去重（由 `@processing.import_dedupe` 折叠） |
| `uid`（number 或 string） | 非空且非 `"0"` → `author.id{domain="jiongciyuan", id=uid}`、`source_author` 与 `origin_id_v1` 的 `author_id`；`"0"`/空/缺失/null → 无 author、`source_author=None`、`author_id=""`；类型非法记 `FieldLoss` 并按匿名处理 |
| `content`（JSON 字符串） | JSON 对象时取内层字段；解析失败或非对象时按纯文本回退（同官方客户端行为，不记损失）：`content` 缺失/非字符串/去空白后为空 → 跳过并记 `FieldLoss`；文本按原样（不 trim）存 `content.body.Text`。内层 `color` 映射 `font.color_argb`（32 位 ARGB：接受 `0..0xFFFFFFFF`、有符号 int32 负数按二补码、`0..0xFFFFFF` 视为不透明 RGB，缺省 `0xFFFFFFFF`；`alpha<0xFF` 时同时写 `opacity = (alpha*100+127)/255`；超出 10 位十进制整数按非法处理；非法值回退 `0xFFFFFFFF` 并记 `FieldLoss`）。内层 `type`：`0`/缺省 → `PLACEMENT_SCROLL_RTL`、`2` → `PLACEMENT_TOP`、`4` → `PLACEMENT_BOTTOM`；其它值按滚动处理并记 `FieldLoss` |
| 元素 `dan_any` | 反向转换载体：`"lossy"` → `AdapterError::LossyReimportRejected`；hex `DanmakuRecord` → 解码并复核 `content_digest` 后无损还原（记录 id/digest/author 来自载体，忽略外层不可信字段） |
| 文件整体字节 | `DanmakuBundle.attachments` 的 `BlobAttachment`（`EXACT_BYTE`，sha256） |
| 适配器配置 `media_id` | 非空时写入 `source_media` 并参与 `origin_id_v1` 的媒体身份材料 |

格式无字号、发送时间、weight 字段：`size_px = None`、`send_time = None`、不发 `WeightSignal`；无 tags 语义。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `jiongciyuan.extra` | 原始 item 对象（去除 `dan_any`）：`id`/`uid`/`time_point`/`content` 及未知键的原始 JSON 值（导出原生记录时优先回放） |
| `dan_any.restored_carrier` | 标准恢复载体标记（唯一判定依据，不依赖 fidelity note）：该来源由内嵌 `dan_any` 恢复（`@dan_any.build_restored_origin` 构造：`source_danmaku=None`、`source_author=None`、无 `dan_any.platform_id`、`origin_id` 使用 `restored:<record.id>`）；二次导出按统一 `resolve_carrier_action` 写内嵌载体（Embed 写 hex、Lossy 写 `"lossy"`、Pure 省略） |
| `dan_any.platform_id` | 标准载荷：平台弹幕 `id` 的 UTF-8 字节（仅 `id` 非空时写入） |

载荷 version 均为 `1U`；`jiongciyuan.extra` 的 `data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出形态：`{"dan_any":{client,impl,version,transformer,transformer_version,data},"code":200,"message":"success","data":{"total":N,"items":[{"id":..,"uid":..,"time_point":..,"content":"<JSON 字符串>"}]}}`；`dan_any` 客户端信息 `data` 取首个来源媒体编号，缺省 `"0"`。
- 每条记录的来源按 Native > Restored > Foreign 选择（`@dan_any.select_primary_origins`），与 origin 挂载顺序无关。
- 原生 jiongciyuan 记录（`origin.platform="jiongciyuan"` 且 `origin.format="jiongciyuan.json"` 且不带 `dan_any.restored_carrier` 标记）：`id`/`uid` 按当前 `source_danmaku` / `author` 语义核对后回放 `jiongciyuan.extra` 原值（缺失/空串写 `null`，item 未知顶层键保留；已编辑时按当前 ID/作者输出：仅 domain 为 `jiongciyuan` 的 ID 计入，沿用原始数字/字符串形态，需新写数值时仅规范十进制整数（无空白/加号/前导零、至多 15 位）写 JSON 数字，其余原样写字符串）；`time_point` 与当前 `position_ms` 一致时回放原值（保留数字/字符串形态），否则写当前毫秒整数；`content` 在原始文本、颜色与不透明度均与当前语义一致时回放原字符串，否则以原始内层对象为底保留未知键并写回 `content`/`color`/`type`（`color` 按 `opacity` 换算 alpha 后写回）；不写逐条 `dan_any`（升级有损产物除外）。
- 跨格式/恢复记录：`id`、`uid` 写 `null`（不把外部记录 ID 当平台 ID，记录身份由内嵌载体保留）；`time_point` 写当前 `position_ms`（缺失按 0）；`content` 由标准语义生成 `{"content":文本,"color":ARGB 整数,"type":0|2|4}` 的 JSON 字符串（`SCROLL_LTR` 折叠为 `0`）。
- 载体动作按 `@dan_any.resolve_carrier_action`：`Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原）；`Lossy` 写 `"lossy"`（重导入抛 `AdapterError::LossyReimportRejected`）；`Pure` 模式省略根级与逐条 `dan_any`。
- 格式边界：`size_px`/`send_time` 单独字段无载体；`opacity` 导出时换算为 ARGB alpha（与 `color_argb` 已有 alpha 一致时保留原值）；`SendTime` 不进 `time_point`；`total` 随导出条目数重算，不保留原始分页总数。

## 配置

- 导入：`DanmakuAdapter::import_bytes_with_config` 接受 `dan_any.v3.AdapterImportOptions` 的 `media_id`（参与 `source_media` 与 `origin_id_v1`）。
- 导出：`DanmakuTransformer::export_bytes_with_config` 接受 `dan_any.v3.AdapterExportOptions` 的 `embed_mode`（`EMBED` / `LOSSY` / `NONE` 对应 `Embed` / `Lossy` / `Pure`）。
