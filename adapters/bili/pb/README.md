# bili-pb adapter

解析哔哩哔哩分段弹幕 PB（`DmSegMobileReply`，端点 `x/v2/dm/web/seg.so` 等；含 mode 7/8/9 高级/代码/BAS 弹幕）。

## 元信息字段

| 字段 | 值 | 来源 |
| --- | --- | --- |
| AdapterInfo.id | `dan_any.adapter.bili-pb` | `BILI_PB_ID` |
| version | `0.1.0` | `PB_ADAPTER_VERSION` |
| platform | `bili` | `info()` |
| carrier | `pb` | `info()` |
| format_version | `None` | `info()` |
| source | `None` | `info()`（segment 是默认来源） |
| format_string() | `bili.pb` | 由 `platform.carrier` 推导 |

`detect()` 命中依据：`DmSegMobileReply` 可解码且 `elems` 非空或 `state != 0`（command/view 响应 elems 为空，不误命中）；仅作提示，宿主需结合平台上下文选择。`bili-pb-bstar` 与本模块 wire 同构，detect 委托本模块。

## 源格式字段 → v3 映射

| 源字段（`DanmakuElem`） | v3 目标 | 说明 |
| --- | --- | --- |
| `id_str` / `id` | `DanmakuRecord.id` | 优先 `id_str`，回退数字 `id`，再交由 Provider |
| `oid` | `OriginRecord.source_media.media_id` | 取首个非零 elem；web PB 常不带 oid |
| `mid_hash` | `Danmaku.author.id` / `source_author` | `domain="bili"` |
| `progress` | `Danmaku.time.position_ms` | 负数值空 + FieldLoss；超 uint32 → `UnsupportedFeature` |
| `ctime` | `Danmaku.send_time` | 秒级 Unix → Timestamp，`nanos=0`；缺失不伪造 |
| `mode` | `appearance.placement` / `content.body` | 1~6→Placement；7/8/9→`Native` + `TAG_ADVANCED`；未知 mode 按滚动 + FieldLoss |
| `pool` | `classification.tags` | 1→字幕、2→高级、3→互动；非标值记 FieldLoss，原值进扩展 |
| `attr` | `classification.tags` + `bili.attr` 扩展 | bit0/1/2 → 保护/直播/高赞；未命名位置位只记 note，原值完整保留 |
| `content` | `content.body` | `Text`（mode 1~6）/ `Native`（7/8/9） |
| `fontsize` | `appearance.font.size_px` | 原值透传 |
| `color` | `appearance.font.color_argb` | RGB888 补不透明 alpha |
| `weight` | `WeightSignal.value` | 算法 `dan_any.bili.convert`；pool=3 且 weight=0 回填 1；负值按 0 + FieldLoss |
| `like_count`、`action`、`animation`、`extra`、`type`、`dm_from` | `bili.elem` 扩展 | 非零/非空时写入 |

Reply 级元数据 `state`、`segment_rules`、`colorful_src` 写入批内共享的 `bili.seg.meta` 扩展。`dan_any_ext`(1000) / `dan_any_lossy`(1001) 为反向还原专用字段（见下）。

未消费字段：`ai_flag`(3)、`context_src`(6)、`colorful`(24)、`oid`(26，仅首个 elem 用于 source_media)、reserved 14/18/20/21；原始响应字节整块内嵌附件兜底（EXACT_BYTE），未知字段不解析、不发明语义。

## 扩展载荷字段

| payload_type | platform | 内部键 | 含义 |
| --- | --- | --- | --- |
| `bili.seg.meta` | `bili` | `state` / `segment_rules` / `colorful_src` | Reply 级状态、分段边界、大会员专属颜色源定义 |
| `bili.origin_mode` | `bili` | `mode` / `pool` | 原始 mode/pool 数值，供导出回放；还原路径也写入 |
| `bili.attr` | `bili` | `attr` | 原始属性位整数（`attr != 0` 时写） |
| `bili.elem` | `bili` | `like_count` / `action` / `animation` / `extra` / `type` / `dm_from` | 非标准语义行字段，导出时读回 like_count/dm_from |
| `bili.restored_carrier` | `bili` | `carrier` | 内嵌还原路径标记（`carrier="dan_any"`），导出时据此强制重新内嵌 |

扩展版本号均为 1。

## 导出与有损标记

`BiliPbTransformer` 输出 `DmSegMobileReply` binpb，三条路由：
- **原生还原**：有 `bili.xml` / `bili.pb` 来源且非还原载体时，直接回放原始 mode/pool/attr/like_count 等行字段；v1/v2 升级产物且运行时有损（`is_upgrade_lossy`）强制走有损标记。
- **跨格式内嵌**：`command`/`up` 等来源或无来源记录，默认 `Embed` 把标准 `DanmakuRecord` 序列化进 `dan_any_ext`(1000)，重导入经 `content_digest` 校验无损还原；还原载体来源每次导出都强制重嵌，避免二次导出丢载体。
- **有损**：`Lossy` 模式写 `dan_any_lossy`(1001)=true，重导入抛 `AdapterError::LossyReimportRejected`。

`skip_command=true` 时跳过携带 `bili.command` 扩展的记录。产物写 `dan_any_client`(1000) 产品标记（含 transformer id 与 chatid）；导入时检出该标记仅记 note。byte fidelity=EXACT_BYTE（原始字节附件），有 FieldLoss 则 semantic fidelity=PARTIAL，否则 EXACT_SEMANTIC。
