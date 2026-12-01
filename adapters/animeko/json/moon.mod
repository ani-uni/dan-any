name = "ani-uni/dan-any-adapter-animeko-json"

version = "0.1.0"

readme = ""

repository = "https://github.com/ani-uni/dan-any"

license = "LGPL-3.0-or-later"

keywords = [ ]

description = "Animeko（open-ani/animeko）弹幕 JSON 适配器：官方弹幕服务 GET /v1/danmaku/{episodeId} 的响应 {danmakuList:[{id,senderId,danmakuInfo:{playTime,color,text,location}}]} 及其裸数组形态"

source = "src"

import {
  "ani-uni/dan-any-proto@0.1.0",
  "ani-uni/dan-any-core@0.1.0",
  "ani-uni/dan-any-adapter-animeko-common@0.1.0",
  "ani-uni/dan-any-util-adapter-common@0.1.0",
  "moonbitlang/protobuf@0.2.0",
  "moonbitlang/x@0.5.9",
}
