// 真实样本（线上 16 811 条 / 23 集中挑选的 11 条代表集，2026-11-30 实测）。
//
// 覆盖：
// - 全部 9 种官方配色方案（barrageUuid 1..9）
// - 双色渐变方案 9（#49DAFA→#ED58FF）与 8（#F6E2BE→#D5AD6E）
// - isBarrageEmoji 0/1；纯表情（$$DGL$$$$DGL$$、$$JDW$$）与图文混排
// - emojiUuidList 单值与重复值（[16,16]）
// - likeNum 0/1/2/3/8/12、unLikeNum 0/1
// - times 1（首条）/6/12/18/19/47/141/340/760/2166
// - 同一秒两条（times=12 桶）
// - color 与 colorList[0] 大小写差异（#ffffff vs #FFFFFF）
//
// 原始文本保持官方紧凑分隔符形态（服务端实际输出，无空格），
// 这样才能验证"导出后与原文逐字节相同"的幂等性。

///|
pub let real_envelope : String = "{\"msgType\":0,\"msg\":\"操作成功\",\"data\":[{\"times\":1,\"barrageList\":[{\"color\":\"#ffffff\",\"memberUuid\":\"18f80288c9414dd4bfa5eca71e291fe5\",\"roleImage\":\"\",\"uuid\":74265743,\"barrageUuid\":1,\"roleUuid\":\"\",\"content\":\"1\",\"colorList\":[\"#ffffff\"],\"likeNum\":0,\"times\":1,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]},{\"times\":6,\"barrageList\":[{\"color\":\"#FFFFFF\",\"memberUuid\":\"0d0bbb3b324f468b83b0832c2d59e8a9\",\"roleImage\":\"\",\"uuid\":74231050,\"barrageUuid\":9,\"roleUuid\":\"\",\"content\":\"終於有啦😄\",\"colorList\":[\"#49DAFA\",\"#ED58FF\"],\"likeNum\":1,\"times\":6,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]},{\"times\":12,\"barrageList\":[{\"color\":\"#ffffff\",\"memberUuid\":\"011743d8b6b74f76ba73f2bda3e4bf25\",\"roleImage\":\"\",\"uuid\":74401300,\"barrageUuid\":1,\"roleUuid\":\"\",\"content\":\"$$DGL$$$$DGL$$\",\"colorList\":[\"#ffffff\"],\"likeNum\":0,\"times\":12,\"isBarrageEmoji\":1,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\",\"emojiUuidList\":[16,16]},{\"color\":\"#FD83A9\",\"memberUuid\":\"34c0fc3772924ccc890a012dbf122164\",\"roleImage\":\"\",\"uuid\":74281016,\"barrageUuid\":4,\"roleUuid\":\"\",\"content\":\"yoyo把声\",\"colorList\":[\"#FD83A9\"],\"likeNum\":0,\"times\":12,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]},{\"times\":18,\"barrageList\":[{\"color\":\"#15DE90\",\"memberUuid\":\"c8985e4f907c4c259949f32fbc91785e\",\"roleImage\":\"\",\"uuid\":74232196,\"barrageUuid\":3,\"roleUuid\":\"\",\"content\":\"夏无双年轻版是璀璨之城二嫂的青春版\",\"colorList\":[\"#15DE90\"],\"likeNum\":3,\"times\":18,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]},{\"times\":19,\"barrageList\":[{\"color\":\"#FFC400\",\"memberUuid\":\"5dbd62378bfb4b5ba23c44d06a00b45e\",\"roleImage\":\"\",\"uuid\":74229957,\"barrageUuid\":2,\"roleUuid\":\"\",\"content\":\"又是这个宽眼距女的……chou\",\"colorList\":[\"#FFC400\"],\"likeNum\":8,\"times\":19,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]},{\"times\":47,\"barrageList\":[{\"color\":\"#8BB8FB\",\"memberUuid\":\"0d0ded679893405b88f7703058865f07\",\"roleImage\":\"\",\"uuid\":74274823,\"barrageUuid\":5,\"roleUuid\":\"\",\"content\":\"居然有那个矮的\",\"colorList\":[\"#8BB8FB\"],\"likeNum\":0,\"times\":47,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]},{\"times\":141,\"barrageList\":[{\"color\":\"#ffffff\",\"memberUuid\":\"ba612c35eec44956920fe2412a2cae30\",\"roleImage\":\"\",\"uuid\":74231760,\"barrageUuid\":1,\"roleUuid\":\"\",\"content\":\"又是这种风格的英文歌 难听\",\"colorList\":[\"#ffffff\"],\"likeNum\":12,\"times\":141,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]},{\"times\":340,\"barrageList\":[{\"color\":\"#FFFFFF\",\"memberUuid\":\"322e75ec4761468face27315d231a279\",\"roleImage\":\"\",\"uuid\":74269039,\"barrageUuid\":8,\"roleUuid\":\"\",\"content\":\"$$JDW$$\",\"colorList\":[\"#F6E2BE\",\"#D5AD6E\"],\"likeNum\":0,\"times\":340,\"isBarrageEmoji\":1,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\",\"emojiUuidList\":[15]}]},{\"times\":760,\"barrageList\":[{\"color\":\"#C884FE\",\"memberUuid\":\"40e8211f16174c878f8805308f8eb376\",\"roleImage\":\"\",\"uuid\":74327847,\"barrageUuid\":6,\"roleUuid\":\"\",\"content\":\"阿卡同阿月\",\"colorList\":[\"#C884FE\"],\"likeNum\":0,\"times\":760,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]},{\"times\":2166,\"barrageList\":[{\"color\":\"#FF3E3E\",\"memberUuid\":\"194e1c79bdfa474e9d981310a5884286\",\"roleImage\":\"\",\"uuid\":74234038,\"barrageUuid\":7,\"roleUuid\":\"\",\"content\":\"一姐是阿佘，妳搞错咗，\",\"colorList\":[\"#FF3E3E\"],\"likeNum\":2,\"times\":2166,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":1,\"roleName\":\"\",\"sactionUuid\":\"48c0d80edda211f19088b8cef6207764\"}]}]}"

///|
/// 裸数组形态（宿主摊平后）
pub let real_bare_array : String = "[{\"color\":\"#ffffff\",\"memberUuid\":\"18f80288c9414dd4bfa5eca71e291fe5\",\"roleImage\":\"\",\"uuid\":74265743,\"barrageUuid\":1,\"roleUuid\":\"\",\"content\":\"1\",\"colorList\":[\"#ffffff\"],\"likeNum\":0,\"times\":1,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]"

///|
/// 包一层 barrageList 形态（宿主裁剪）
pub let real_wrapped : String = "{\"barrageList\":[{\"color\":\"#49DAFA\",\"memberUuid\":\"c6c2a8f9d5e34b0c8a1f6d3e2b9c7a50\",\"roleImage\":\"\",\"uuid\":74231050,\"barrageUuid\":9,\"roleUuid\":\"\",\"content\":\"終於有啦😄\",\"colorList\":[\"#49DAFA\",\"#ED58FF\"],\"likeNum\":1,\"times\":6,\"isBarrageEmoji\":0,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":0,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\"}]}"

///|
/// 单条最小合法（只有 5 个签名键 + 必要字段）
pub let minimal_item : String = "{\"msgType\":0,\"data\":[{\"times\":0,\"barrageList\":[{\"uuid\":1,\"content\":\"hi\",\"times\":0,\"colorList\":[\"#FFFFFF\"],\"barrageUuid\":1}]}]}"

///|
/// 渐变 + 全信号单条
pub let rich_item : String = "{\"msgType\":0,\"data\":[{\"times\":340,\"barrageList\":[{\"color\":\"#FFFFFF\",\"memberUuid\":\"b9ce79ed759ba1a5c2f8e4d1a6b3c905\",\"roleImage\":\"\",\"uuid\":74269039,\"barrageUuid\":8,\"roleUuid\":\"\",\"content\":\"$$JDW$$\",\"colorList\":[\"#F6E2BE\",\"#D5AD6E\"],\"likeNum\":7,\"times\":340,\"isBarrageEmoji\":1,\"vodUuid\":\"8890f397d7f311f19088b8cef6207764\",\"unLikeNum\":2,\"roleName\":\"\",\"sactionUuid\":\"48b7f628dda211f19088b8cef6207764\",\"emojiUuidList\":[15]}]}]}"

///|
/// 同一秒两条（验证桶内多条）
pub let same_second : String = "{\"msgType\":0,\"data\":[{\"times\":12,\"barrageList\":[{\"uuid\":74401300,\"content\":\"$$DGL$$$$DGL$$\",\"times\":12,\"colorList\":[\"#ffffff\"],\"barrageUuid\":1,\"isBarrageEmoji\":1,\"emojiUuidList\":[16,16]},{\"uuid\":74281016,\"content\":\"yoyo把声\",\"times\":12,\"colorList\":[\"#FD83A9\"],\"barrageUuid\":4,\"isBarrageEmoji\":0}]}]}"

///|
/// 空桶数组（该集无弹幕）
pub let empty_buckets : String = "{\"msgType\":0,\"msg\":\"操作成功\",\"data\":[]}"
