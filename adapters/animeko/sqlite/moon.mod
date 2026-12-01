name = "ani-uni/dan-any-adapter-animeko-sqlite"

version = "0.1.0"

readme = ""

repository = "https://github.com/ani-uni/dan-any"

license = "LGPL-3.0-or-later"

keywords = [ ]

description = "Animeko（open-ani/animeko）本地 Room SQLite 数据库只读适配器：读 danmaku 表 10 列，支持 WAL 副文件快照；SQLite 磁盘格式由 prowk/moonsqlitefile 纯 MoonBit 解析"

source = "src"

import {
  "ani-uni/dan-any-proto@0.1.0",
  "ani-uni/dan-any-core@0.1.0",
  "ani-uni/dan-any-adapter-animeko-common@0.1.0",
  "prowk/moonsqlitefile@0.8.1",
  "moonbitstack/moonbase@0.5.1",
  "moonbitlang/protobuf@0.2.0",
  "moonbitlang/x@0.5.9",
}
