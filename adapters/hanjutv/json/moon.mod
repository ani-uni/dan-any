name = "ani-uni/dan-any-adapter-hanjutv-json"

version = "0.1.0"

readme = ""

repository = "https://github.com/ani-uni/dan-any"

license = "LGPL-3.0-or-later"

keywords = [ ]

description = "韩剧TV / 韩小圈（hanjutv）弹幕 JSON 适配器：hxqapi.hiyun.tv/api/danmu/playItem/list 明文通道，danmus 数组与裸数组两种 envelope，含 sc/ec 渐变色与 lc 点赞权重"

source = "src"

import {
  "ani-uni/dan-any-proto@0.1.0",
  "ani-uni/dan-any-core@0.1.0",
  "ani-uni/dan-any-adapter-hanjutv-common@0.1.0",
  "ani-uni/dan-any-util-adapter-common@0.1.0",
  "moonbitlang/protobuf@0.2.0",
  "moonbitlang/x@0.5.9",
}
