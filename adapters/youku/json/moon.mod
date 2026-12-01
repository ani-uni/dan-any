name = "ani-uni/dan-any-adapter-youku-json"

version = "0.1.0"

readme = ""

repository = "https://github.com/ani-uni/dan-any"

license = "LGPL-3.0-or-later"

keywords = [ ]

description = "优酷（Youku）弹幕 JSON 适配器：mtop 的 mopen.youku.danmu.list 原始响应与其内层 payload，以及 CDN 的 res-danmu listUrl 分片，三种 envelope 共享同一 item 结构"

source = "src"

import {
  "ani-uni/dan-any-proto@0.1.0",
  "ani-uni/dan-any-core@0.1.0",
  "ani-uni/dan-any-adapter-youku-common@0.1.0",
  "ani-uni/dan-any-util-adapter-common@0.1.0",
  "moonbitlang/protobuf@0.2.0",
  "moonbitlang/x@0.5.9",
}