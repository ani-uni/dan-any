# iqiyi-pb adapter

源格式：爱奇艺弹幕 protobuf（`.br` 分片解压后的 `Danmu` 消息；官方 `Danmu.proto` 原样入库，仅追加私有字段 1000/1001）。解压与格式判别不在适配器内。

## 元信息字段

| 字段 | 值 |
|---|---|
| AdapterInfo.id | `dan_any.adapter.iqiyi-pb` |
| platform | `iqiyi` |
| carrier | `pb` |
| format_version | `None` |
| source | `None` |
| format_string() | `iqiyi.pb` |

`detect()` 依据：字节含 `A00000`，且可扫描的顶层字段存在字段 1（wire 2）字符串值为 `"A00000"`（iqiyi 专有签名，区分 bili `DmSegMobileReply`）。

## 源格式字段 → v3 映射

| 源字段（`BulletInfo`） | v3 目标 |
|---|---|
| `contentId`(1) | `source_danmaku.id`；`origin_id_v1` 材料；`record.id` 由 `RecordIdProvider` 生成；前 13 位可推导发送时间 |
| `content`(2) | `content.body.Text`（`specialEffectType` 命中时 → `Native` + `TAG_ADVANCED`）；空文本跳过 + `FieldLoss` |
| `showTime`(6，秒字符串) | `time.position_ms`（整数秒 ×1000，不是 100ms 单位） |
| `parentId`(3)≠0 | `TAG_INTERACTIVE` |
| `contentType`(12) 0/2/8/9、100/108、200/208、其它 | `PLACEMENT_SCROLL_RTL` / `TOP` / `BOTTOM` / `UNSPECIFIED` + `FieldLoss`；官方渲染依据，`position`(10) 不作定位，不一致记 note |
| `color`(8，6 位 hex) | `font.color_argb`（非法回退 `0xFFFFFF` + `FieldLoss`） |
| `font`(7) | 不发 `size_px`（官方渲染不读，实为样式组合 ID） |
| `opacity`(9，0-10) | 不进 `FontStyle.opacity`（v3 尺度 0-100，无官方语义） |
| `colorInfo`(63, JSON) `type=1`+≥2 色 | `TextGradient`（`orientation` → `angle_deg`）；完整 JSON 仍进 `iqiyi.raw` |
| `userInfo.uid`(17 内字段 2) | `Author.id{domain="iqiyi"}`（空 → `anonymous`）；其余 userInfo 字段进 `iqiyi.user` |
| `addTime`(60，13 位毫秒) / `contentId` 前 13 位 | `send_time`（毫秒精度，缺失记 `FieldLoss`） |
| `likeCount`(14)/`plusCount`(15)/`dissCount`(16)/`scoreLevel`(33) | `WeightSignal`（`algorithm_id="dan_any.iqiyi.convert"`, `algorithm_version="v1-percentile"`；1/2/3 档用全量 P950 阈值） |
| 段级 `code`/`sum`/`validSum`/`duration`/`ts`/`makeVersion`/`entry_ints` | `iqiyi.doc` |
| 全部官方字段（含未建模号） | `iqiyi.raw`（按字段号转可读名，未知号保留数字键；17/20/1000/1001 除外） |
| `minVersion`(20) 子字段 | `iqiyi.min_version` |
| 记录字节区间 | `OriginLink.RecordLocator.ByteRange`；整个段进 `DanmakuBundle.attachments` |

不消费字段：`font`→size_px、`opacity`→FontStyle.opacity、`position`→定位均被显式拒绝（平台未提供该语义）；`specialEffectType`/`colorInfo`/`addTime` 等 v2 未映射字段已补齐；原始字节全部保留于附件与扩展。

## 扩展载荷字段

| payload_type | 内部键含义 |
|---|---|
| `iqiyi.doc` | `code`/`sum`/`valid_sum`/`duration`/`ts`/`make_version`/`entry_ints`（段级元数据） |
| `iqiyi.raw` | 官方字段号→原始字符串（如 `color`/`contentType`/`colorInfo`/`specialEffectType`/`subType`/`score` 等），导出按号回放 |
| `iqiyi.user` | `userInfo` 全量字段（`senderAvatar`/`uid`/`udid`/`name`/`vipLevel` 等，契约外号用数字键） |
| `iqiyi.min_version` | `minVersion` 子字段：`iPhone`/`iPad`/`GPhone`/`GPad` |
| `dan_any.upgrade.tip` | v1/v2 升级提示（platform=`danuni`；若存在则导出走有损标记） |

载荷 version 均为 `1U`，`data` 为 JSON UTF-8 字节。

### 私有字段 1000/1001

| 字段号 | 契约名 | 含义 |
|---|---|---|
| 1000 | `dan_any_ext` (`bytes`) | 反向转换器载体：`hex(DanmakuRecord)` 或 ASCII `"lossy"`；官方字段最大号为 73，proto3 未知字段规则使旧客户端忽略 |
| 1001 | `dan_any_client` (`string`) | 产物客户端信息 JSON（`client`/`impl`/`version`/`transformer`/`transformer_version`/`data`），只写首条 bulletInfo；导入仅记 note |

## 导出与有损标记

- 输出形态：官方 `Danmu` PB 结构，全部字段从 `iqiyi.raw`/`iqiyi.user`/`iqiyi.min_version`/`iqiyi.doc` 按号回放，再用标准语义覆盖 `content`(2)/`showTime`(6)/`contentType`(12)/`color`(8)/`addTime`(60)/`userInfo.uid`；按 60 秒桶分组写出。导出按 Native > Restored > Foreign 选择主来源。
- 带 iqiyi 原生来源（`format=iqiyi.xml`/`iqiyi.pb` 且不带 `dan_any.restored_carrier`）→ 直转无 1000；升级产物/运行时有损 → 字段 1000 写 `"lossy"`。带 `dan_any.restored_carrier` 的 Restored 来源及其他外部来源按策略处理：`Embed` 写内嵌记录字节，`Lossy` 写 `"lossy"`，`Pure` 省略；字段 1001 在非 Pure 策略下写产物客户端信息。
- 还原身份：重导入内嵌记录经 `content_digest` 复核无损还原，生成统一 Restored origin（无 `source_danmaku`/`source_author`/`dan_any.platform_id`，`origin_id` 按 `restored:<record.id>` / `anonymous` 构造，`ByteRange` 定位）。
- 跨格式嵌入：`"lossy"` 载体（含被误写为 hex 的 lossy 哨兵）重导入抛 `AdapterError::LossyReimportRejected`。
