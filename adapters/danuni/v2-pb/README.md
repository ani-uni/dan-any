# danuni-v2-pb adapter

解析 DanUni 项目组内通用交换协议 v2 的二进制 PB 载体（`danuni.danmaku.v1.ListDanResponse`）。DanUni v1/v2 不是外部弹幕平台，而是项目组内通用交换格式；`platform` 取 `danuni` 命名空间。

## 元信息字段

| 字段 | 值 | 来源 |
| --- | --- | --- |
| AdapterInfo.id | `dan_any.adapter.danuni-v2-pb` | `DANUNI_V2_PB_ID` |
| version | `0.1.0` | `PB_ADAPTER_VERSION` |
| platform | `danuni` | `info()` |
| carrier | `binpb` | `info()` |
| format_version | `Some("v2")` | `info()` |
| source | `None` | `info()` |
| format_string() | `danuni.v2.binpb` | 由 `platform.version.carrier` 推导 |
| 权重算法 | `danuni.v2.import` | `DANUNI_PB_IMPORT_ALGO` |

`detect()` 命中依据：整体解码 `ListDanResponse` 成功且 `danmakus` 非空（生成的 PB reader 对空字节也会返回默认值，必须要求正向证据）。来源记录的 `format` 为 `danuni.v2.binpb`。

## 源格式字段 → v3 映射

| 源字段（`Danmaku`） | v3 目标 | 说明 |
| --- | --- | --- |
| `soid` | `OriginRecord.source_danmaku` / OriginID | 解析 `<id>@<domain>`；空值 → `anonymous@danuni`（可用 `default_domain` 调整）；OriginID=`origin_id_v1(domain, danmaku_id=id)` |
| `sender_id` | `Danmaku.author.id` | 同规则解析，空值 → `anonymous@danuni` |
| `dmid` | `DanmakuRecord.id` | v1（出现 `extra_v1`）或空值时重新生成 |
| `progress` | `Danmaku.time.position_ms` | int32 毫秒透传 |
| `mode`（枚举） | `appearance.placement` / `content.body` | 0→滚动、1→底部、2→顶部、3→逆向、4(Ext)→`Native` + `TAG_ADVANCED`；`mode_ext_check` 命中时强制 4 |
| `pool`（枚举） | `classification.tags` | 1(Sub)→字幕、2(Adv)→高级、3(Ix)→互动 |
| `attr` | `classification.tags` + `danuni.v2.attr` 扩展 | `Protect`→保护、`FromLive`→直播；其余 attr 名原样进扩展 |
| `content` | `content.body` | `Text`（普通）/ `Native`（Ext） |
| `ctime` | `Danmaku.send_time` | PB `Timestamp` 直接携带，无损 |
| `weight` | `WeightSignal.value` | 算法 `danuni.v2.import` |
| `fontsize` | `appearance.font.size_px` | 原值透传 |
| `color` | `appearance.font.color_argb` | 原值透传 |
| `platform` | `danuni.v2.platform` 扩展 | 原样字节 |
| `extra` | `danuni.v2.extra` 扩展 | JSON 字符串原样解析后保留 |
| `extra_v1`（v1） | `danuni.v2.extra` 扩展 | 迁移：`bili.dmid`/`bili.mid` 数字 → 字符串；解析失败记 FieldLoss |

未消费字段：`extra_v1` 旧字符串本身（迁移后只留 v2 形态）；`Reported`/`Unchecked`/`HasEvent`/`Hide` 等联邦 attr 名（与 JSON 侧同规则丢弃）。原始 binpb 字节整块内嵌附件（EXACT_BYTE）。

## 扩展载荷字段

| payload_type | platform | 内部键 | 含义 |
| --- | --- | --- | --- |
| `danuni.v2.extra` | SOID domain | 原 `extra` 对象键 | v2 `extra` / v1 `extra_v1` 迁移结果 |
| `danuni.v2.attr` | SOID domain | JSON 字符串数组 | 原始 attr 名数组（非空时写） |
| `danuni.v2.platform` | SOID domain | （纯文本字节） | 原始 platform 字符串 |

扩展版本号均为 1。Transformer 导出时从扩展还原 `extra`/`attr`/`platform`；`HighLike` 靠原始 attr 保留，`Compatible` 由 semantic fidelity（PARTIAL/UNKNOWN）推导；v1 的 `extra_v1` 在导出时恒为 `None`，写回 `extra`。

## 导出与有损标记

`DanuniV2PbTransformer` 输出 `ListDanResponse` binpb：按 records 逐条还原 mode/pool/attr/font/color/content/ctime/weight/soid/dmid，`mode`/`pool` 由数值转回 PB 枚举；带来源记录的 SOID 从 `source_danmaku` 还原，缺失用 `default_domain` 兜底；无 `ctime` 时 PB 字段留空。RichText 内容无 v2 等价物，降级为空串（能力报告由调用方处理）。

本模块无内嵌无损载体或 `dan_any` 有损标记：`extra_v1` 迁移、解析失败等按 FieldLoss + semantic PARTIAL 标记，`Compatible` 属性据此在导出时补回。byte fidelity=EXACT_BYTE（原始文件附件），semantic fidelity=PARTIAL/EXACT_SEMANTIC。
