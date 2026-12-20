# dongmanguo-json adapter

源格式：动漫共和国（原 OmoFun）弹幕 JSON。新版官方客户端（`com.sdmnfowa.soad.p1`）通过 RDIC 语义接口 `danmaku.list` 获取弹幕；同一服务在 REST 网关提供等价路由：

```
POST https://qbfbf.zshtys888.com/api/v1/app/client/comment/danmaku
     （或 http://1.14.219.185:7090 / https://rgxbm.xiaoxiangkj.com）
```

请求体（esdk-v3 加密，使用官方 bootstrap 配置里的 `masterSecret` 作会话密钥；适配器外完成）：

```json
{"videoId":"318186725879181350","playerCode":"cn","episodeNum":1,"timeFrom":0,"timeTo":60000}
```

- `videoId` 为作品 ID（`/video/search`、`/video/detail` 返回的 `id`）；`playerCode` 为线路（`/video/detail` 的 `player[].playerCode`，如 `cn`/`newup-jp`）；`episodeNum` 为 1 起始集号。
- `timeFrom`/`timeTo` 可选，单位毫秒（闭区间）；省略则返回整集全部弹幕。
- 请求头需带 `User-Agent: Myuko Ktor Client`、`X-App-Id`、`X-Platform: android`、`X-Timestamp`、`X-Nonce`、`X-Signature`（`md5(timestamp + nonce + appId + signSecret)`）及 `X-Request-Id`/`X-Session-Id`/`X-Trace-Id`/`X-Span-Id`；响应头带 `X-Encrypted: esdk-v3`，响应体同样用 esdk-v3 加密。bootstrap 配置由 `GET /api/v1/app/client/auth/bootstrap.jpg?appId=<appId>&sv=<sv>&_t=<ms>`（带上述默认请求头）返回的隐写 JPEG 解密得到；签名/加密/寻址均在适配器外完成。
- REST 路由为 `/api/v1/app/client/comment/danmaku`（`/api/v1/app/client/danmaku/list` 返回 404）；APK 内对应语义 op 名为 `danmaku.list`，参数形状相同。

解密后的响应为明文 JSON：

```json
{"timestamp":1797769932686,"code":200,"success":true,"msg":"操作成功","requestId":"...",
 "data":{"list":[
   {"id":"326765836264103946","text":"滚动","time":325,"color":"#FFFFFF",
    "author":"318258958771953664","likes":1,"fontSize":25,"skinId":"0",
    "authorType":"user","reportableTarget":true},
   {"id":3,"text":"底部","time":1509,"type":2,"color":"#80FF0000",
    "author":"42","likes":2,"fontSize":36,"skinId":"0","authorType":"user",
    "isSelf":true,"canReport":true,"canBlock":true,"liked":true,"reportableTarget":true}
 ],"poolKey":"video:318186725879181350","total":2}}
```

- `time` 为相对视频起点的毫秒整数（number 或数字字符串）。
- `color` 为 `#RGB` / `#ARGB` / `#RRGGBB` / `#AARRGGBB`（可省略 `#`）；8 位按 `AARRGGBB` 解释。
- `type` 缺省/0=滚动、1=顶部、2=底部、7=高级（文本 trim 后以 `[` 开头并以 `]` 结尾时生效）。
- `fontSize` 为 18/25/36 三档（小/中/大；官方以 25 为基准缩放 0.72/1/1.44）；缺失/0 按官方 `fromWire` 视为 25。
- `effect` 为官方特效名（`GLOW`/`RAINBOW`/`POP`/`SHAKE`/`NEON`/`TRAIL`/`WAVE`/`BOUNCE`/`BLOOM`/`TYPEWRITER`/`PULSE`/`FLIP3D`/`GEM`/`NEON_WAVE`/`GLOW_TRAIL`/`RAINBOW_WAVE`，大小写不敏感）；`skinId` 为 `"0"` 表示无皮肤。
- `author` 为作者 ID 字符串（number 也可），`"0"`/空表示匿名；`authorType` 为 `user`/`system`。
- `likes`、`isSelf`、`canReport`、`canBlock`、`reportableTarget`、`liked` 为平台侧统计/权限/点赞状态。
- `poolKey` 与 `total` 为响应级元数据。

也接受经最多 4 层 `.data` 对象包裹后的 `{list:...}`、裸 `{list:...}` 对象与裸 list 数组；空 list 仅在带 `code`/`success`/`msg` 的官方信封或同时带 `poolKey`/`total` 时命中检测。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.dongmanguo-json` |
| platform | `dongmanguo` |
| carrier | `json` |
| format_version | `None` |
| source | `None` |
| format_string() | `dongmanguo.json` |

Transformer：`dan_any.transformer.dongmanguo-json`（`format_string()` 同为 `dongmanguo.json`）。

`detect()` 依据：根为含合法 item（`time` 可解析为整数且 `text` 为字符串，并带 `color`/`id`/`fontSize` 之一）的非空数组；或根/最多 4 层 `.data` 对象含 `list` 数组且至少一条 item 合法；空 `list` 仅在官方信封（`code` 且 `success`/`msg`/`message`）或同时带 `poolKey` 与 `total` 时命中。

## 字段 → v3 映射

| 源字段 | v3 目标 |
|---|---|
| `data.list[i]` | 依次导入；记录定位 `RecordLocator.Ordinal` 为输入数组下标；非对象元素跳过并记 `FieldLoss` |
| `time`（毫秒整数，number 或数字字符串） | `time.position_ms`（整数直取；负数/小数/超 uint32 上限/缺失跳过该条并记 `FieldLoss`） |
| `text`（字符串） | 文本按原样（不 trim）存 `content.body`；缺失/非字符串/去空白后为空跳过并记 `FieldLoss` |
| `color`（字符串） | `font.color_argb`：`#RRGGBB`→`0xFFRRGGBB`；`#AARRGGBB`（以及 `#RGB`/`#ARGB` 逐位扩展）按 ARGB 解析，`alpha<255` 时同时写 `opacity = (alpha*100+127)/255`；缺失/null 回退 `0xFFFFFFFF`（不记损失）；格式非法回退 `0xFFFFFFFF` 并记 `FieldLoss` |
| `type`（整数） | 缺省/0→`PLACEMENT_SCROLL_RTL`、1→`PLACEMENT_TOP`、2→`PLACEMENT_BOTTOM`、7→滚动（文本为 `[]` 包裹时置高级，见下）；其它值或非整数按滚动并记 `FieldLoss` |
| `fontSize`（整数） | 18/25/36 原值写入 `font.size_px`；缺失/null/0 视为 25（不记损失）；其它值回退 25 并记 `FieldLoss` |
| `effect`（字符串） | 官方识别到的特效名按需要特殊渲染处理：`content.body = Native(文本 UTF-8)` + `classification.tags = [TAG_ADVANCED]`；未知字符串按官方 `parseLenient` 回退无特效（原值保留在扩展）；非字符串记 `FieldLoss` 并按无特效处理 |
| `skinId`（字符串） | 非空且非 `"0"` 按皮肤弹幕处理：`content.body = Native(文本 UTF-8)` + `TAG_ADVANCED`；非字符串记 `FieldLoss` 并按无皮肤处理 |
| `type=7` + 文本 `[]` 包裹 | `TAG_ADVANCED` + `content.body = Native(文本 UTF-8)`（validator 要求两者共存）；否则按普通滚动文本处理 |
| `id`（number 或 string） | 平台弹幕 ID（按 JSON 数字原文/字符串文本作身份）：写入 `DanmakuRecord.id`、`source_danmaku.id`、`origin_id_v1` 的 `danmaku_id`、`dan_any.platform_id`；空/缺失时记录 id 由 `RecordIdProvider` 生成，origin 材料退化用语义内容摘要 + 同摘要出现次序（`digest:<hex>:<occ>`），不写 `source_danmaku`/`dan_any.platform_id`；类型非法记 `FieldLoss`。适配器内不做重复 ID 去重（由 `@processing.import_dedupe` 折叠） |
| `author`（number 或 string） | 非空且非 `"0"` → `author.id{domain="dongmanguo", id=author}`、`source_author` 与 `origin_id_v1` 的 `author_id`；`"0"`/空/缺失/null → 无 author、`source_author=None`、`author_id=""`；类型非法记 `FieldLoss` 并按匿名处理 |
| `authorType`/`likes`/`isSelf`/`canReport`/`canBlock`/`reportableTarget`/`liked` | 不映射为语义字段；原值保存在 `dongmanguo.extra` |
| 元素 `dan_any` | 反向转换载体：`"lossy"` → `AdapterError::LossyReimportRejected`；hex `DanmakuRecord` → 解码并复核 `content_digest` 后无损还原（记录 id/digest/作者来自载体，忽略外层不可信字段） |
| 文件整体字节 | `DanmakuBundle.attachments` 的 `BlobAttachment`（`EXACT_BYTE`，sha256） |
| 适配器配置 `media_id` | 非空时写入 `source_media` 并参与 `origin_id_v1` 的媒体身份材料 |

格式无发送时间、weight 字段：`send_time = None`、不发 `WeightSignal`；`poolKey`/`total` 不写入标准语义，导出时 `total` 按条目数重算。`effect`/`skinId` 的特殊渲染标记以 `TAG_ADVANCED` + `Native` 表达，原始字段值保留在扩展载荷中。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `dongmanguo.extra` | 原始 item 对象（去除 `dan_any`）：`id`/`text`/`time`/`type`/`color`/`author`/`likes`/`fontSize`/`skinId`/`effect`/`authorType`/`isSelf`/`canReport`/`canBlock`/`reportableTarget`/`liked` 及未知键的原始 JSON 值（导出原生记录时优先回放） |
| `dan_any.restored_carrier` | 标准恢复载体标记（唯一判定依据，不依赖 fidelity note）：该来源由内嵌 `dan_any` 恢复（`@dan_any.build_restored_origin` 构造：`source_danmaku=None`、`source_author=None`、无 `dan_any.platform_id`、`origin_id` 使用 `restored:<record.id>`）；二次导出按统一 `resolve_carrier_action` 写内嵌载体（Embed 写 hex、Lossy 写 `"lossy"`、Pure 省略） |
| `dan_any.platform_id` | 标准载荷：平台弹幕 `id` 的 UTF-8 字节（仅 `id` 非空时写入） |

载荷 version 均为 `1U`；`dongmanguo.extra` 的 `data` 为 JSON UTF-8 字节。

## 导出与有损标记

- 输出形态：`{"dan_any":{client,impl,version,transformer,transformer_version,data},"code":200,"success":true,"msg":"操作成功","data":{"list":[...],"poolKey":"video:<media_id>","total":N}}`；`dan_any` 客户端信息 `data` 取首个来源媒体编号，缺省 `"0"`；`poolKey` 由媒体编号重建为 `video:<media_id>`。
- 每条记录的来源按 Native > Restored > Foreign 选择（`@dan_any.select_primary_origins`），与 origin 挂载顺序无关。
- 原生 dongmanguo 记录（`origin.platform="dongmanguo"` 且 `origin.format="dongmanguo.json"` 且带 `dongmanguo.extra`）：未知顶层键保留；`id`/`author` 按当前 `source_danmaku`/`author` 语义核对后回放原值（形态保留，未改时原样回放；已编辑时写当前字符串，空值写 `""`）；`time` 与当前 `position_ms` 一致时回放原值（保留数字/字符串形态），否则写当前毫秒整数；`color` 解析结果与当前有效 ARGB 一致时回放原字符串，否则写 `#RRGGBB`（不透明）/`#AARRGGBB`（半透明）；`fontSize` 在档位一致时回放原值，否则按当前 `size_px` 映射 18/25/36（其它值回退 25）；`type` 在位置/高级语义一致时回放原值（`type=7` 但文本非 `[]` 包裹时语义等同滚动 0，保留原值 7），否则写 0/1/2/7；`effect`/`skinId` 在仍保留 `TAG_ADVANCED` 时回放原值，否则清空（`effect` 省略或原样，`skinId` 写 `"0"`）；其余平台字段（`likes`/`authorType`/权限/点赞状态等）原样回放，缺失时写默认值（`likes=0`、`authorType="user"`、`isSelf`/`canReport`/`canBlock`/`reportableTarget` 为 `false`、`skinId="0"`；可空的 `liked` 缺失时省略）。不写逐条 `dan_any`（升级有损产物除外）。
- 跨格式/恢复记录：`id`、`author` 写 `""`（不把外部记录 ID/作者当平台身份，记录身份由内嵌载体保留）；`time` 写当前 `position_ms`（缺失按 0）；`color`/`fontSize`/`type` 由标准语义生成；`skinId` 写 `"0"`；`authorType="user"`、`likes=0`、权限布尔字段 `false`；不写 `effect`。记录带 `TAG_ADVANCED` 且文本为 `[]` 包裹、位置为滚动时写 `type=7`。
- 载体动作按 `@dan_any.resolve_carrier_action`：`Embed` 写 `hex(DanmakuRecord)`（重导入经 `content_digest` 复核无损还原）；`Lossy` 写 `"lossy"`（重导入抛 `AdapterError::LossyReimportRejected`）；`Pure` 模式省略根级与逐条 `dan_any`。
- 格式边界：`effect`/`skinId` 的标准语义仅通过 `TAG_ADVANCED` 保留，具体特效名/皮肤 ID 仅在原生扩展中；`send_time`/`bold`/`gradient` 无载体；`poolKey`/`total` 不保留原始值（`total` 重算）。

## 配置

- 导入：`DanmakuAdapter::import_bytes_with_config` 接受 `dan_any.v3.AdapterImportOptions` 的 `media_id`（参与 `source_media` 与 `origin_id_v1`）。
- 导出：`DanmakuTransformer::export_bytes_with_config` 接受 `dan_any.v3.AdapterExportOptions` 的 `embed_mode`（`EMBED` / `LOSSY` / `NONE` 对应 `Embed` / `Lossy` / `Pure`）。
