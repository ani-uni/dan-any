// 红果短剧真实/合成弹幕样本（2026-11-30 采集）。
//
// Web 样本来自官网 /api/pc/danmaku 一手抓包：
//   hongguo-research/api_danmaku_sample.sanitized.json
//   hongguo-research/api_danmaku_cursor.sanitized.json
// App 样本按官方 APK 7.2.4/7.4.7 反编译模型（NovelComment / CommentExpand /
// DanmakuPositionType）+ 社区结构化样本合成，**非一手抓包**（签名接口需设备签名）。
// MoonBit 无三引号字符串；以下均为单行转义 JSON 文本。

///|
/// Web 一手样本：10 条（含 [尬笑] 表情码），30s 窗口第一页
pub let real_web_response : String = "{\"isSuccess\":true,\"data\":{\"has_more\":true,\"next_offset\":0,\"next_query_time_ms\":\"30000\",\"items\":[{\"offset_time\":\"0\",\"offset_time_ms\":\"945\",\"id\":\"7710481261032604478\",\"content\":\"这个发型真好看\"},{\"offset_time\":\"2\",\"offset_time_ms\":\"2091\",\"id\":\"7711250123959075646\",\"content\":\"开大车的确实辛苦\"},{\"offset_time\":\"2\",\"offset_time_ms\":\"2790\",\"id\":\"7711157226599072536\",\"content\":\"这个发型真好看\"},{\"offset_time\":\"4\",\"offset_time_ms\":\"4713\",\"id\":\"7712133371184579353\",\"content\":\"集数挺感人啊[尬笑]\"},{\"offset_time\":\"9\",\"offset_time_ms\":\"9496\",\"id\":\"7713805116251718462\",\"content\":\"开大车的确实辛苦\"},{\"offset_time\":\"11\",\"offset_time_ms\":\"11732\",\"id\":\"7710923644509192984\",\"content\":\"400多集留住了我\"},{\"offset_time\":\"15\",\"offset_time_ms\":\"15064\",\"id\":\"7712642888589034302\",\"content\":\"集数挺感人啊[尬笑]\"},{\"offset_time\":\"21\",\"offset_time_ms\":\"21234\",\"id\":\"7712901265751262014\",\"content\":\"集数挺感人啊[尬笑]\"},{\"offset_time\":\"24\",\"offset_time_ms\":\"24059\",\"id\":\"7709783499055121176\",\"content\":\"老演员了\"},{\"offset_time\":\"27\",\"offset_time_ms\":\"27809\",\"id\":\"7712628085104952088\",\"content\":\"可是你两长得很像啊\"}],\"next_cursor\":\"{\\\"start_offset_time\\\":0,\\\"end_offset_time\\\":30000}\"}}"

///|
/// Web 一手样本：第 2 页（cursor 响应），4 条 + has_more:false
pub let real_web_cursor : String = "{\"isSuccess\":true,\"data\":{\"has_more\":false,\"next_offset\":0,\"next_query_time_ms\":\"60000\",\"items\":[{\"offset_time\":\"30\",\"offset_time_ms\":\"30687\",\"id\":\"7711671163860337470\",\"content\":\"王桂枝你是个狠人[笑哭]\"},{\"offset_time\":\"30\",\"offset_time_ms\":\"30688\",\"id\":\"7713443909092885273\",\"content\":\"王桂枝你是个狠人[笑哭]\"},{\"offset_time\":\"35\",\"offset_time_ms\":\"35716\",\"id\":\"7712957909235188514\",\"content\":\"这个重生设定好爽[爱慕][爱慕][爱慕]\"},{\"offset_time\":\"46\",\"offset_time_ms\":\"46842\",\"id\":\"7710573615960982297\",\"content\":\"这集数感人\"}],\"next_cursor\":\"{\\\"start_offset_time\\\":30000,\\\"end_offset_time\\\":60000}\"}}"

///|
/// Web 合成空窗口（合法：has_more=false + 游标字段，无 items）
pub let web_empty : String = "{\"isSuccess\":true,\"data\":{\"has_more\":false,\"next_offset\":0,\"next_query_time_ms\":\"60000\"}}"

///|
/// Web 合成边界：坏 id / 空 content / 超界 ms / 只有 offset_time / 未知键
pub let web_variants : String = "{\"isSuccess\":true,\"data\":{\"has_more\":false,\"next_query_time_ms\":\"60000\",\"items\":[{\"offset_time\":\"1\",\"offset_time_ms\":\"1500\",\"id\":\"0\",\"content\":\"坏 id\"},{\"offset_time\":\"2\",\"offset_time_ms\":\"2500\",\"id\":\"7710000000000000001\",\"content\":\"   \"},{\"offset_time\":\"3\",\"offset_time_ms\":\"4294967296\",\"id\":\"7710000000000000002\",\"content\":\"超界毫秒\"},{\"offset_time\":\"4\",\"id\":\"7710000000000000003\",\"content\":\"只有秒\",\"unknown_key\":{\"a\":1}},{\"offset_time_ms\":\"-1\",\"id\":\"7710000000000000004\",\"content\":\"负毫秒\"}],\"extra_doc\":42}}"

///|
/// App 合成样本（非一手抓包）：4 条，覆盖位置 0/1/2/非法值、digg、create_timestamp
pub let app_sample : String = "{\"code\":0,\"message\":\"success\",\"data\":{\"data_list\":[{\"comment\":{\"comment_id\":\"8800000000000000001\",\"text\":\"滚动弹幕\",\"create_timestamp\":1794998625,\"status\":1,\"comment_type\":52,\"common\":{\"content\":{\"text\":\"滚动弹幕\"}},\"expand\":{\"offset_time\":12340,\"danmaku_position_type\":0},\"stat\":{\"digg_count\":12},\"user_info\":{\"user_id\":\"u-1\"}}},{\"comment\":{\"comment_id\":\"8800000000000000002\",\"common\":{\"content\":{\"text\":\"顶部弹幕\"}},\"expand\":{\"offset_time\":20340,\"danmaku_position_type\":2},\"stat\":{\"digg_count\":0}}},{\"comment\":{\"comment_id\":\"8800000000000000003\",\"common\":{\"content\":{\"text\":\"底部弹幕\"}},\"expand\":{\"offset_time\":30340,\"danmaku_position_type\":1},\"stat\":{\"digg_count\":99}}},{\"comment\":{\"comment_id\":\"8800000000000000004\",\"common\":{\"content\":{\"text\":\"未知位置\"}},\"expand\":{\"offset_time\":40340,\"danmaku_position_type\":3},\"stat\":{\"digg_count\":1}}}],\"extra\":{\"next_query_danmaku_list_time\":30000},\"common_list_info\":{\"cursor\":\"next\",\"has_more\":true}}}"

///|
/// App 合成空窗口
pub let app_empty : String = "{\"code\":0,\"data\":{\"data_list\":[],\"extra\":{\"next_query_danmaku_list_time\":30000},\"common_list_info\":{\"cursor\":\"\",\"has_more\":false}}}"

///|
/// App 合成边界：缺 comment / 坏时间 / 越界 timestamp / 空文本 / 破损 dan_any
pub let app_variants : String = "{\"code\":0,\"data\":{\"data_list\":[{\"extra_field\":\"no comment\"},{\"comment\":{\"comment_id\":\"8800000000000000005\",\"common\":{\"content\":{\"text\":\"坏时间\"}},\"expand\":{\"offset_time\":-1,\"danmaku_position_type\":0},\"create_timestamp\":1794998626}},{\"comment\":{\"comment_id\":\"8800000000000000006\",\"common\":{\"content\":{\"text\":\"坏时间戳\"}},\"expand\":{\"offset_time\":1000},\"create_timestamp\":1}},{\"comment\":{\"comment_id\":\"8800000000000000007\",\"common\":{\"content\":{\"text\":\"   \"}},\"expand\":{\"offset_time\":2000}}},{\"comment\":{\"comment_id\":\"8800000000000000008\",\"common\":{\"content\":{\"text\":\"坏载体\"}},\"dan_any\":\"lossy\",\"expand\":{\"offset_time\":3000}}}],\"common_list_info\":{\"cursor\":\"x\",\"has_more\":false}}}"

///|
/// 非 hongguo 的裸数组 JSON（detect 必须拒绝）
pub let not_hongguo : String = "[{\"content\":\"hello\",\"offset_time_ms\":1000}]"

///|
/// 带 item 签名但缺平台容器的对象（detect 必须拒绝）
pub let no_container : String = "{\"items\":[{\"content\":\"hello\",\"id\":\"1\",\"offset_time_ms\":\"1000\"}]}"
