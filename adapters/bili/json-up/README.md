# bili-json-up adapter

解析哔哩哔哩创作中心弹幕管理接口（`x/v2/dm/search`，`data.result[]`）返回的 JSON 弹幕。

## 元信息字段

| 字段 | 值 | 来源 |
| --- | --- | --- |
| AdapterInfo.id | `dan_any.adapter.bili-json-up` | `BILI_JSON_UP_ID` |
| version | `0.1.0` | `JSON_UP_ADAPTER_VERSION` |
| platform | `bili` | `info()` |
| carrier | `json` | `info()` |
| format_version | `None` | `info()` |
| source | `Some("up")` | `info()` |
| format_string() | `bili.json.up` | 由 `platform.carrier.source` 推导 |

`detect()` 命中依据：JSON 根对象含 `data` 对象（先用字节包含 `"data"` 预筛，再解析确认）；导入时另校验 `code/result`，非零 `code` 报 `MalformedInput`。来源记录的 `format` 为旧名 `bili.up`。

## 源格式字段 → v3 映射

| 源字段（`data.result[]` 条目） | v3 目标 | 说明 |
| --- | --- | --- |
| `id_str` / `id` | `DanmakuRecord.id` | 优先 `id_str`；缺失时回退 `id`，再交由 `RecordIdProvider` |
| `oid` | `OriginRecord.source_media.media_id` | 平台 `bili`；同时进 OriginID 材料 |
| `mid` | `Danmaku.author.id` / `source_author` | `domain="bili"`，明文 mid |
| `progress` | `Danmaku.time.position_ms` | 毫秒；越界或缺失 → time 置空 + FieldLoss |
| `ctime` | `Danmaku.send_time` | 秒级 Unix → Timestamp，`nanos=0`；缺失不伪造 |
| `mode` | `appearance.placement` / `content.body` | 1/2/3→滚动、4→底部、5→顶部、6→逆向；7/8/9→`Native` + `TAG_ADVANCED` |
| `pool` | `classification.tags` | 1→字幕、2→高级、3→互动；非标值记 FieldLoss，原值保留 |
| `attrs` | `classification.tags` + `bili.attr` 扩展 | 1-based 位号串 → 标准 tag 投影；原始串入扩展 |
| `msg` | `content.body` | `Text`（普通）/ `Native`（高级）；缺失记 FieldLoss |
| `fontsize` | `appearance.font.size_px` | 缺省 25 |
| `color` | `appearance.font.color_argb` | hex 字符串 → RGB888 补不透明 alpha；非法回退白色 + FieldLoss |

未消费字段：`type`、`aid`、`bvid`、`mid_hash`、`uname`、`uface`、`title`、`p_title`、`cover`、`state`、`self_seen`、`like_count`、`user_like`、`is_charge`、`is_charge_plus`、`following`、`extra_cps`。整行 JSON 原样进 `bili.up` 扩展；`like_count/user_like` 无换算公式，不发明权重、不发 `WeightSignal`；`state/self_seen` 治理语义只由扩展承载，不进标准 tags。

## 扩展载荷字段

| payload_type | platform | 内部键 | 含义 |
| --- | --- | --- | --- |
| `bili.up` | `bili` | 整行 JSON 原键 | 原样保留整行条目（EXACT_SEMANTIC），含所有未消费字段 |
| `bili.attr` | `bili` | `attrs` | 创作中心 1-based 位号逗号串，仅 `bits.raw != 0` 时写入 |

扩展版本号均为 1。

## 导出与有损标记

本模块无独立 transformer；`bili.xml` / `bili.pb` 转换器遇到 `bili.up` 来源时按“无可回放原生行”处理：默认 `Embed` 把标准 `DanmakuRecord` 内嵌到目标载体（PB `dan_any_ext`=1000 / XML `dan_any=HEX`），重导入经 `content_digest` 校验无损还原并生成带 `dan_any.restored_carrier` 的统一 Restored origin（无外层平台身份，`origin_id` 按 `restored:<record.id>` / `anonymous` 构造）；`Lossy` 写 PB `dan_any_lossy`=1001=true / XML `dan_any="lossy"`，重导入抛 `AdapterError::LossyReimportRejected`。PB 产物另写 `dan_any_client`=1000 产品标记。原始输入字节整块内嵌附件（byte fidelity=EXACT_BYTE），有 FieldLoss 时 semantic fidelity=PARTIAL，否则 EXACT_SEMANTIC。
