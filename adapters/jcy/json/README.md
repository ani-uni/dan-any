# jcy-json adapter

源格式：囧次元官方原生客户端（`com.mating.hszzs`）弹幕 JSON。`POST https://new-tv.tiankongshuyu.cn/api/bullet/searchForBulletComments` 的请求体为 `{"searchKeyword":"<作品名>","openTime":<起秒>,"closeTime":<止秒>}`（按 30 秒窗口逐片拉取，服务端时间窗为闭区间），响应为明文 JSON：

```json
{"code":200,"message":"操作成功","data":[
  {"time":8,"list":[{"my":false,"content":"滚动","color":"#ffffff"}]},
  {"time":12,"list":[{"my":true,"content":"红色","color":"#FF0000"}]}
]}
```

- `time` 为相对视频起点的整数秒（或数字字符串）。
- `list` 项固定 `my`（布尔）、`content`、`color`（`#RRGGBB`，也兼容 `#AARRGGBB`）；无位置、字号、作者、弹幕 ID 字段。
- 登录：`POST /api/login/new/login`（`boxId` 等设备标识，返回 `data.token`），后续请求头带 `satoken`；`/api/bullet/...` 未登录返回业务码 `5003`。客户端请求头含 `version`、`channel`、`appPackageName`、`subChannelId`、`deviceId`、`deviceBrand`、`deviceModel`、`product_id`、`adId`、`satoken`、`oaid`、`umid`、`boxid`、`appName`、`imei`、`versionName`；签名/登录/抓取均在适配器外完成。

也接受经最多 4 层 `.data` 对象包裹后的分组数组与裸分组数组；根级 `code`/`message` 仅作为官方信封判定材料。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.jcy-json` |
| platform | `jcy` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `jcy.json` |

Transformer：`dan_any.transformer.jcy-json`（`format_string()` 同为 `jcy.json`）。

`detect()` 依据：根为含合法分组（`time` 可解析为整数秒且 `list` 含同时有字符串 `content` 与 `color` 的对象）的非空数组；或根/最多 4 层 `.data` 对象含 `data` 分组数组（非空时至少一个合法分组，空数组仅在带 `code`、`message` 的官方信封下命中）。

## 字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `data[g].list[i]` | 按分组/条目顺序展平导入；记录定位 `RecordLocator.Ordinal` 为展平下标；非对象分组/条目跳过并记 `FieldLoss` |
| `data[g].time`（整数秒，number 或数字字符串） | `time.position_ms = time * 1000`；负数/小数/超 uint32 毫秒上限/缺失时跳过该条并记 `FieldLoss` |
| `list[i].content`（字符串） | 文本按原样（不 trim）存 `content.body.Text`；缺失/非字符串/去空白后为空 → 跳过并记 `FieldLoss` |
| `list[i].color`（字符串） | `font.color_argb`：`#RRGGBB` → `0xFFRRGGBB`；`#AARRGGBB` 的 `alpha<255` 时同时写 `opacity = (alpha*100+127)/255`；缺失/null 回退 `0xFFFFFFFF`（不记损失）；格式非法回退 `0xFFFFFFFF` 并记 `FieldLoss` |
| `list[i].my` | 不映射为语义字段；原值保存在 `jcy.bullet.extra` |
| 位置/作者/平台 ID | 无 `type`/`uid`/`id`：全部导入为 `PLACEMENT_SCROLL_RTL`、无 author、无 `source_danmaku`/`dan_any.platform_id`；记录 id 由 `RecordIdProvider` 生成，origin 材料退化用语义内容摘要 + 同摘要出现次序 |
| 元素 `dan_any` | 反向转换载体：`"lossy"` → `AdapterError::LossyReimportRejected`；hex `DanmakuRecord` → 解码并复核 `content_digest` 后无损还原（记录 id/digest/作者来自载体，忽略外层不可信字段） |
| 文件整体字节 | `DanmakuBundle.attachments` 的 `BlobAttachment`（`EXACT_BYTE`，sha256） |
| 适配器配置 `media_id` | 非空时写入 `source_media` 并参与 `origin_id_v1` 的媒体身份材料 |

格式无字号、发送时间、weight 字段：`size_px = None`、`send_time = None`、不发 `WeightSignal`；无 tags 语义。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `jcy.bullet.extra` | 原始数据：`{"time":<原始分组 time 值>,"item":{<原始 list 项去除 dan_any>}}`（导出原生记录时回放 `my`、颜色字符串与 item 未知键） |
| `dan_any.restored_carrier` | 标准恢复载体标记（唯一判定依据，不依赖 fidelity note）：该来源由内嵌 `dan_any` 恢复（`@dan_any.build_restored_origin` 构造：`source_danmaku=None`、`source_author=None`、无 `dan_any.platform_id`、`origin_id` 使用 `restored:<record.id>`）；二次导出按统一 `resolve_carrier_action` 写内嵌载体（Embed 写 hex、Lossy 写 `"lossy"`、Pure 省略） |

载荷 version 均为 `1U`；扩展的 `data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出 `{"dan_any":{...},"code":200,"message":"操作成功","data":[{"time":<秒>,"list":[{"my":<bool>,"content":"...","color":"#rrggbb"}]}]}`；同一秒的记录合并进同一分组，分组顺序按记录首次出现的秒序保持（不额外排序）。`dan_any` 客户端信息 `data` 取首个来源媒体编号，缺省 `"0"`。
- 每条记录的来源按 Native > Restored > Foreign 选择（`@dan_any.select_primary_origins`），与 origin 挂载顺序无关。
- 原生记录（`jcy.bullet.extra`）：`my`、`color` 原值在语义一致时回放（`color` 解析结果与当前 ARGB 一致时保留原字符串，否则写当前颜色的小写 `#rrggbb` / `#aarrggbb`）；item 未知顶层键保留；`content` 写当前文本，`time` 写当前 `position_ms / 1000` 整数秒；跨格式/恢复记录写 `my:false`、`content`、`color` 由标准语义生成。
- 载体动作按 `@dan_any.resolve_carrier_action`：`Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原）；`Lossy` 写 `"lossy"`（重导入抛 `AdapterError::LossyReimportRejected`）；`Pure` 模式省略根级与逐条 `dan_any`。
- 格式边界：仅秒级时间，毫秒余数按整秒截断（`position_ms / 1000`）；`opacity` 按 alpha 百分比换算为 `#aarrggbb`（alpha=255 写 `#rrggbb`），无字号、发送时间与位置字段。

## 配置

- 导入：`DanmakuAdapter::import_bytes_with_config` 接受 `dan_any.v3.AdapterImportOptions` 的 `media_id`（参与 `source_media` 与 `origin_id_v1`）。
- 导出：`DanmakuTransformer::export_bytes_with_config` 接受 `dan_any.v3.AdapterExportOptions` 的 `embed_mode`（`EMBED` / `LOSSY` / `NONE` 对应 `Embed` / `Lossy` / `Pure`）。
