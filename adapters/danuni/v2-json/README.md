# danuni-v2-json adapter

解析 DanUni 项目组内通用交换协议 v2 的 JSON 载体（`UniDMObj` 数组；v1 特征自动迁移）。DanUni v1/v2 不是外部弹幕平台，而是项目组内通用交换格式；`platform` 取 `danuni` 命名空间。

## 元信息字段

| 字段 | 值 | 来源 |
| --- | --- | --- |
| AdapterInfo.id | `dan_any.adapter.danuni-v2-json` | `DANUNI_V2_JSON_ID` |
| version | `0.1.0` | `ADAPTER_VERSION` |
| platform | `danuni` | `info()` |
| carrier | `json` | `info()` |
| format_version | `Some("v2")` | `info()` |
| source | `None` | `info()` |
| format_string() | `danuni.v2.json` | 由 `platform.version.carrier` 推导 |
| 权重算法 | `danuni.v2.import` | `DANUNI_IMPORT_ALGO` |

`detect()` 命中依据：根为 JSON 数组，且含字节级 `"SOID"` 或 `"senderID"`，并且数组为空或至少一个对象带 v2/v1 独有字段（`SOID`/`senderID`/`progress`/`pool`/`attr`/`DMID`/`extraStr`）；避免吞掉 dplayer/artplayer/animeko 的裸数组。来源记录的 `format` 为 `danuni.v2.json`。

## 源格式字段 → v3 映射

| 源字段（`UniDMObj`） | v3 目标 | 说明 |
| --- | --- | --- |
| `SOID` | `OriginRecord.source_danmaku` / OriginID | 解析 `<id>@<domain>`；缺省 `anonymous@danuni`（可用 `default_domain` 调整）；OriginID=`origin_id_v1(domain, danmaku_id=id)` |
| `senderID` | `Danmaku.author.id` | 同规则解析，缺省 `anonymous@danuni` |
| `DMID` | `DanmakuRecord.id` | v2 信任原值；v1 重新生成 |
| `progress` | `Danmaku.time.position_ms` | 毫秒；v1 浮点秒 → 毫秒截断；超出 uint32 → time 置空 + FieldLoss |
| `mode` | `appearance.placement` / `content.body` | 0→滚动、1→底部、2→顶部、3→逆向、4(Ext)→`Native` + `TAG_ADVANCED`；`mode_ext_check` 命中时强制 4 |
| `pool` | `classification.tags` | 1(Sub)→字幕、2(Adv)→高级、3(Ix)→互动 |
| `attr` | `classification.tags` + `danuni.v2.attr` 扩展 | `Protect`→保护、`FromLive`→直播；HighLike 等原样进扩展 |
| `content` | `content.body` | `Text`（普通）/ `Native`（Ext） |
| `ctime` | `Danmaku.send_time` | 支持数字秒/毫秒、`"123n"`、ISO8601 UTC；缺省不伪造（v2 会填 now）+ FieldLoss |
| `weight` | `WeightSignal.value` | 算法 `danuni.v2.import` |
| `fontsize` | `appearance.font.size_px` | 缺省 25 |
| `color` | `appearance.font.color_argb` | 原值透传，缺省 `0xffffff` |
| `extra` | `danuni.v2.extra` 扩展 | v2 对象原样保留 |
| `platform` | `danuni.v2.platform` 扩展 | 原样字节；null/缺省不写 |
| `extraStr`（v1） | `danuni.v2.extra` 扩展 | 解析为对象，`bili.dmid`/`bili.mid` 数字 → 字符串；解析失败记 FieldLoss |

未消费字段：`Reported`/`Unchecked`/`HasEvent`/`Hide` 等联邦 attr 名（按映射规范丢弃）；v1 旧 `DMID` 不信任、重新生成。原始文件整块内嵌附件（EXACT_BYTE），按数组下标 `Ordinal` 定位单条记录。

## 扩展载荷字段

| payload_type | platform | 内部键 | 含义 |
| --- | --- | --- | --- |
| `danuni.v2.extra` | SOID domain | 原 `extra` 对象键 | v2 扩展对象 / v1 `extraStr` 迁移结果 |
| `danuni.v2.attr` | SOID domain | JSON 字符串数组 | 原始 attr 名数组（非空时写） |
| `danuni.v2.platform` | SOID domain | （纯文本字节） | 原始 platform 字符串 |

扩展版本号均为 1。Transformer 导出时从这些扩展还原 `extra`/`attr`/`platform`；`HighLike` 由原始 attr 保留，`Compatible` 由 semantic fidelity（PARTIAL/UNKNOWN）推导。

## 导出与有损标记

`DanuniV2JsonTransformer` 输出全量（非 minify）JSON 数组；字段序与 v2 全量输出一致（`SOID`、`progress`、`mode`、`fontsize`、`color`、`senderID`、`content`、`ctime`、`weight`、`pool`、`attr`、`platform`、`extra`、`DMID`）。带来源记录按扩展和身份回放；无来源/无 SOID 时用 `default_domain` 兜底；`ctime` 输出 ISO8601 UTC（恒带毫秒，如 `...000Z`）；RichText 内容无 v2 等价物，降级为空串（能力报告由调用方处理）。

本模块无内嵌无损载体或 `dan_any` 有损标记：v1 progress 秒→毫秒截断、缺省 ctime、解析失败的 extraStr 等按 FieldLoss + semantic PARTIAL 标记，`Compatible` 属性据此在导出时补回。byte fidelity=EXACT_BYTE（原始文件附件），semantic fidelity=PARTIAL/EXACT_SEMANTIC。
