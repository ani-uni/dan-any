name = "ani-uni/dan-any-util-adapter-common"

version = "0.1.0"

readme = ""

repository = "https://github.com/ani-uni/dan-any"

license = "LGPL-3.0-or-later"

keywords = [ ]

description = "适配器共用小工具：颜色（RGB/ARGB、hex、渐变色标）、文本（content oneof 取文本）、JSON（UTF-8 解析、对象键值、扩展载荷写入）、XML 词法归一化（命名实体语义解码 / 非法字符处理 / 原始字节位置映射）。收拢各适配器逐字节重复的实现。"

source = "src"

import {
  "ani-uni/dan-any-proto@0.1.0",
  "ani-uni/dan-any-core@0.1.0",
  "moonbit-community/html@0.2.5",
}
