# bili-pb-command adapter

解析哔哩哔哩互动弹幕 PB（`DmWebViewReply.command_dms`，端点 `x/v2/dm/web/view` / APP `DmView`；含 `#UP#` / `#LINK#` / `#ATTENTION#` / `#VOTE#` 指令）。

## 元信息字段

| 字段 | 值 | 来源 |
| --- | --- | --- |
| AdapterInfo.id | `dan_any.adapter.bili-pb-command` | `BILI_PB_COMMAND_ID` |
| version | `0.1.0` | `PB_COMMAND_ADAPTER_VERSION` |
| platform | `bili` | `info()` |
| carrier | `pb` | `info()` |
| format_version | `None` | `info()` |
| source | `Some("command")` | `info()` |
| format_string() | `bili.pb.command` | 由 `platform.carrier.source` 推导 |
| 权重常量 | `11` | `CMD_WEIGHT_V2`（对齐 v2 command-grpc.ts） |

`detect()` 命中依据：`DmWebViewReply` 可解码且 `command_dms` 或 `special_dms` 非空。来源记录的 `format` 为 `bili.command`（旧名）。

## 源格式字段 → v3 映射

| 源字段（`CommandDm`） | v3 目标 | 说明 |
| --- | --- | --- |
| `id_str` / `id` | `DanmakuRecord.id` | 优先 `id_str`，回退数字 `id`，再交由 Provider |
| `oid` | `OriginRecord.source_media.media_id` / OriginID 材料 | 平台 `bili` |
| `mid` | `Danmaku.author.id` / `source_author` | `domain="bili"` |
| `progress` | `Danmaku.time.position_ms` | 负值置空 + FieldLoss |
| `ctime` | `Danmaku.send_time` | 东八区墙钟串 `"YYYY-MM-DD HH:mm:ss"`，显式 +08:00 解析为 UTC，`nanos=0`；缺失/格式不符不伪造 + FieldLoss |
| `attr` | `classification.tags` + `bili.attr` 扩展 | bit0/1/2 标准投影；未命名置位记 note，原值入扩展 |
| `content` | `content.body` | `Native` + `TAG_ADVANCED` |
| `command` | `bili.command` 扩展 | 指令类型；v3 不单独设标准字段 |
| `extra` | `bili.command` 扩展 | 尽量解析为 JSON 对象内嵌，失败保留原字符串 |
| （固定） | `appearance.placement` | `PLACEMENT_UNSPECIFIED`（卡片位置由 extra 坐标表达），字号 25、白色 |
| （固定） | `WeightSignal.value=11` | 算法 `dan_any.bili.convert`，对齐 v2 投影常量 |

`DmWebViewReply` 级 `state`、`count`、`special_dms` 写入批内共享的 `bili.view.meta` 扩展。

未消费字段：`id` 数值（除回退 id）、`mtime`、`type`、`auto_create`、`count_down`、`extra` 的具体坐标/投票结构（整条 JSON 保留在 `bili.command` 扩展），以及 view 的 `text`、`text_side`、`dm_sge`、`flag`、`player_config`、`report_filter_content`、`expressions`、`activity_meta` 等元数据字段。`special_dms`（BAS/代码专包 URL）只进扩展，专包本体需另用 seg 适配器导入。TargetRecord 交互关系留给 Processing，不在 adapter 建立。原始响应字节整块内嵌附件（EXACT_BYTE）。

## 扩展载荷字段

| payload_type | platform | 内部键 | 含义 |
| --- | --- | --- | --- |
| `bili.command` | `bili` | `id` / `oid` / `mid` / `command` / `content` / `progress` / `ctime` / `mtime` / `extra` / `id_str` / `type` / `auto_create` / `count_down` / `attr` | 整条 CommandDm 的 JSON；64 位 id 一律十进制字符串（避免 >2^53 精度丢失），`extra` 尽量解析为对象内嵌 |
| `bili.attr` | `bili` | `attr` | 原始属性位整数（`attr != 0` 时写） |
| `bili.view.meta` | `bili` | `state` / `count` / `special_dms` | view 级状态、弹幕总数（字符串）、专包 URL 列表 |

扩展版本号均为 1。

## 导出与有损标记

本模块无独立 transformer。携带 `bili.command` 扩展的记录不可映射回 `DmSegMobileReply` 普通弹幕：`bili-pb` / `bili-xml` 转换器默认 `skip_command=true` 跳过；若关闭跳过，则按“无可回放原生行”处理：默认 `Embed` 把标准 `DanmakuRecord` 内嵌（`dan_any_ext`(1000) / `dan_any=HEX`），重导入经 `content_digest` 无损还原并生成带 `dan_any.restored_carrier` 的统一 Restored origin（无外层平台身份，`origin_id` 按 `restored:<record.id>` / `anonymous` 构造）；`Lossy` 写 `dan_any_lossy`(1001)=true / `dan_any="lossy"`，重导入抛 `AdapterError::LossyReimportRejected`。byte fidelity=EXACT_BYTE（原始字节附件），有 FieldLoss 则 semantic fidelity=PARTIAL，否则 EXACT_SEMANTIC。
