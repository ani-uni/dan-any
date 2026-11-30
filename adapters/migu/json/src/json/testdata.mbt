// 咪咕视频真实弹幕样本（来自 dango 项目保存的解密响应，100 条中的代表条目）。
// 为便于内嵌，使用转义引号的单行字符串。

///|
pub let real_envelope : String =
  "{\"code\":200,\"message\":null,\"body\":{\"result\":[{\"msg\":\"为什么五条悟不立个束缚以今后都不吃荞麦面为代价让以后吃下的所有咒灵都是荞麦面味的\",\"numid\":\"896207552\",\"textcolor\":\"FBFFFF\",\"SPointY\":0,\"playtime\":22,\"pic\":\"\",\"type\":\"6\",\"SPointX\":0,\"uid\":\"686960587\",\"EPointY\":0,\"vipLevel\":\"4\",\"EPointX\":0,\"textsize\":\"18\",\"cid\":\"896207384\",\"commentId\":\"6869605871794310072083\",\"ts\":\"261110192752275\",\"tsl\":1794310072286,\"priority\":1,\"praiseCount\":0,\"l\":40,\"z\":1,\"aiScore\":5,\"hp\":false},{\"msg\":\"打卡\",\"numid\":\"896207552\",\"textcolor\":\"FBFFFF\",\"SPointY\":0,\"playtime\":54,\"pic\":\"\",\"type\":\"6\",\"SPointX\":0,\"uid\":\"1856467140\",\"EPointY\":0,\"vipLevel\":\"0\",\"EPointX\":0,\"textsize\":\"18\",\"cid\":\"896207384\",\"commentId\":\"18564671401793853136524\",\"ts\":\"261105123216762\",\"tsl\":1793853136774,\"priority\":1,\"praiseCount\":0,\"l\":2,\"z\":1,\"aiScore\":0,\"hp\":false},{\"msg\":\"？？\",\"textcolor\":\"\",\"SPointY\":0,\"playtime\":43,\"type\":\"6\",\"SPointX\":0,\"colorList\":\"#FAD29A,#FFCB8A,#FEB775\",\"cStart\":\"#FAD29A\",\"EPointY\":0,\"EPointX\":1,\"textsize\":\"18\",\"uid\":\"1640632735\",\"commentId\":\"16406327351738562416826\",\"ts\":\"250203140017198\",\"tsl\":1738562417206,\"hp\":false},{\"msg\":\"二刷了\",\"playtime\":17,\"type\":\"5\",\"textcolor\":\"FDA5D9\",\"CStart\":\"FFBFC9\",\"CEnd\":\"FF72AC\",\"uid\":\"1724814027\",\"commentId\":\"17248140271732407807336\",\"tsl\":1732407807563,\"textsize\":\"18\",\"hp\":false},{\"msg\":\"S\",\"playtime\":36,\"type\":\"4\",\"textcolor\":\"\",\"colorList\":\"#FFBFC9,#FF9EBF,#FF72AC\",\"cStart\":\"#FFBFC9\",\"cEnd\":\"#FF72AC\",\"EPointX\":1,\"uid\":\"1640632735\",\"commentId\":\"16406327351738562416899\",\"tsl\":1738562417206,\"textsize\":\"18\",\"hp\":false}]},\"timeStamp\":1796010265065}"

///|
pub let real_bare_array : String =
  "[{\"msg\":\"夏油～\",\"sPointY\":0,\"numid\":\"896207552\",\"sPointX\":0,\"textcolor\":\"FFFFFF\",\"playtime\":43,\"pic\":\"\",\"type\":\"0\",\"textsize\":\"18\",\"uid\":\"476632985\",\"commentId\":\"4766329851725191292900\",\"tsl\":1725191293170,\"hp\":false}]"

///|
pub let real_wrapped : String =
  "{\"result\":[{\"msg\":\"打卡\",\"playtime\":3,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"uid\":\"686960587\",\"commentId\":\"6869605871794310072084\",\"tsl\":1794310072286,\"hp\":false}]}"

///|
pub let empty_result : String = "{\"code\":200,\"message\":null,\"body\":{\"result\":[]}}"

///|
pub let non_migu_object : String = "{\"code\":0,\"data\":[{\"p\":\"1,1,16777215\",\"m\":\"hello\"}]}"

///|
pub let rich_item : String =
  "{\"result\":[{\"msg\":\"渐变测试\",\"playtime\":9,\"type\":\"5\",\"textcolor\":\"\",\"colorList\":\"#DCEEFF,#AEB9FF,#A0A1FF\",\"CStart\":\"DCEEFF\",\"CEnd\":\"A0A1FF\",\"SPointX\":0,\"SPointY\":0,\"EPointX\":1,\"EPointY\":0,\"uid\":\"1334486505\",\"commentId\":\"13344865051793613782318\",\"ts\":\"261105123216762\",\"tsl\":1793613782495,\"priority\":1,\"praiseCount\":5,\"hp\":true,\"vipLevel\":\"4\",\"textsize\":\"1\",\"numid\":\"896207552\",\"pic\":\"https://img.cmvideo.cn/avatar.png\",\"aiScore\":3,\"l\":4,\"z\":1}]}"

///|
pub let minimal_item : String =
  "{\"result\":[{\"msg\":\"hi\",\"playtime\":0,\"type\":\"6\",\"textcolor\":\"FBFFFF\",\"uid\":\"1\",\"commentId\":\"100\"}]}"

///|
pub let invalid_item : String =
  "{\"result\":[{\"msg\":\"   \",\"playtime\":-1,\"type\":\"6\",\"textcolor\":\"not-a-color\",\"uid\":\"\",\"commentId\":\"\"}]}"
