name = "ani-uni/dan-any-adapter-tencent-pb"

version = "0.1.0"

readme = ""

repository = "https://github.com/ani-uni/dan-any"

license = "LGPL-3.0-or-later"

keywords = [ ]

description = "腾讯视频（Tencent Video / qqlive）弹幕 protobuf 适配器（dm.video.qq.com 的 barrage/app 路径，DMSegment 30 秒分片与 DMCommentListResponse 分片索引）"

source = "src"

import {
  "ani-uni/dan-any-proto@0.1.0",
  "ani-uni/dan-any-core@0.1.0",
  "ani-uni/dan-any-adapter-tencent-common@0.1.0",
  "ani-uni/dan-any-util-adapter-common@0.1.0",
  "moonbitlang/protobuf@0.2.0",
  "moonbitlang/x@0.5.9",
}
