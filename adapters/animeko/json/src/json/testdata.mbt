// Animeko 弹幕真实样本（2026-11-29 实测抓取，原样内嵌，不裁剪字段）。
//
// 来源：GET https://danmaku-cn.myani.org/v1/danmaku/1353850（199 条）
// 按「location × color」去重后取代表记录，覆盖线上实际出现的全部组合：
//   NORMAL + -1 / NORMAL + 16777215 / NORMAL + 16740277 /
//   TOP + 16762173 / TOP + 16777215 / NORMAL + -1（大 playTime）
// 字段集与官方 OpenAPI 模型 AniDanmaku / AniDanmakuInfo / AniDanmakuLocation 完全一致。
//
// **实测补充**：8 个 episodeId、7 个非空共 376 条里从未出现 BOTTOM，
// 故 BOTTOM 与「senderId 为空」「playTime=0」三种形态用人工构造样本覆盖（下方标注 synthetic）。

///|
/// 官方响应 envelope（6 条实测记录，字段原样）
pub fn animeko_response_sample() -> String {
  "{\"danmakuList\":[" +
  "{\"id\":\"00ede863-ddd8-4744-8e5e-564e87d0280a\",\"senderId\":\"ae22372b-71ee-494b-b002-bfab5b6ac782\",\"danmakuInfo\":{\"playTime\":415776,\"color\":-1,\"text\":\"暴露了\",\"location\":\"NORMAL\"}}," +
  "{\"id\":\"58c4f865-e918-4577-88da-79a0d96c2d06\",\"senderId\":\"c66f38df-8452-45b3-8e08-2ea1c5320217\",\"danmakuInfo\":{\"playTime\":1661585,\"color\":16777215,\"text\":\"整段垮掉\",\"location\":\"NORMAL\"}}," +
  "{\"id\":\"8c9303f3-3bd1-473d-ac3f-50dd87ff9c97\",\"senderId\":\"bc98d7f2-8458-4e2e-b3fe-2658f9093872\",\"danmakuInfo\":{\"playTime\":1142790,\"color\":16762173,\"text\":\"给给\",\"location\":\"TOP\"}}," +
  "{\"id\":\"79e85a75-ba70-46eb-ab6a-bad024e1db4b\",\"senderId\":\"0196c6d6-c097-426c-82b2-711af1fd1f9c\",\"danmakuInfo\":{\"playTime\":1627928,\"color\":16740277,\"text\":\"？？？\",\"location\":\"NORMAL\"}}," +
  "{\"id\":\"81127371-e112-4a17-a181-0ce41d3d3f43\",\"senderId\":\"ae307412-4b24-4137-8e4e-f5018f33aeba\",\"danmakuInfo\":{\"playTime\":2838515,\"color\":16777215,\"text\":\"请解释出这里绳子滑走的意义（4分）\",\"location\":\"TOP\"}}," +
  "{\"id\":\"02edde16-bd29-46da-b9c9-7b30998eea0c\",\"senderId\":\"257e4c1b-d1ac-4345-bff2-32f61d0b570a\",\"danmakuInfo\":{\"playTime\":4012985,\"color\":-1,\"text\":\"666\",\"location\":\"NORMAL\"}}" +
  "]}"
}

///|
/// 裸数组形态（用户自存 danmakuList 内容；取实测第 1 条）
pub fn animeko_bare_array_sample() -> String {
  "[{\"id\":\"00ede863-ddd8-4744-8e5e-564e87d0280a\",\"senderId\":\"ae22372b-71ee-494b-b002-bfab5b6ac782\",\"danmakuInfo\":{\"playTime\":415776,\"color\":-1,\"text\":\"暴露了\",\"location\":\"NORMAL\"}}]"
}

///|
/// 实测样本 + 2 条 synthetic（BOTTOM、senderId 空、playTime=0）。
/// synthetic 只覆盖官方枚举里存在但线上样本未出现的形态，字段名与取值类型与官方一致。
pub fn animeko_with_synthetic_sample() -> String {
  "{\"danmakuList\":[" +
  "{\"id\":\"00ede863-ddd8-4744-8e5e-564e87d0280a\",\"senderId\":\"ae22372b-71ee-494b-b002-bfab5b6ac782\",\"danmakuInfo\":{\"playTime\":415776,\"color\":-1,\"text\":\"暴露了\",\"location\":\"NORMAL\"}}," +
  // synthetic：BOTTOM + playTime=0 + 彩色
  "{\"id\":\"synthetic-bottom\",\"senderId\":\"synthetic-sender-1\",\"danmakuInfo\":{\"playTime\":0,\"color\":16740277,\"text\":\"底部弹幕 😀\",\"location\":\"BOTTOM\"}}," +
  // synthetic：senderId 空串 → anonymous
  "{\"id\":\"synthetic-no-sender\",\"senderId\":\"\",\"danmakuInfo\":{\"playTime\":5000,\"color\":16777215,\"text\":\"匿名发送\",\"location\":\"NORMAL\"}}" +
  "]}"
}

///|
/// 边界样本（人工构造，官方不会发；只验证边界处理）
pub fn animeko_edge_sample() -> String {
  "{\"danmakuList\":[" +
  "{\"id\":\"edge-empty-text\",\"senderId\":\"s1\",\"danmakuInfo\":{\"playTime\":100,\"color\":-1,\"text\":\"\",\"location\":\"NORMAL\"}}," +
  "{\"id\":\"edge-bad-location\",\"senderId\":\"s2\",\"danmakuInfo\":{\"playTime\":200,\"color\":-1,\"text\":\"位置非法\",\"location\":\"SIDEWAYS\"}}," +
  "{\"id\":\"edge-neg-time\",\"senderId\":\"s3\",\"danmakuInfo\":{\"playTime\":-5,\"color\":-1,\"text\":\"负时间\",\"location\":\"NORMAL\"}}" +
  "]}"
}
