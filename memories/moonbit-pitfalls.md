# MoonBit 易踩坑

- 断言不带 `!`：`assert_eq(...)`、`assert_true(...)`；`try?` 已移除，用
  `try Ok(expr) catch { e => Err(e) }`。
- 顶层 `let mut` 不可用，用 `Ref`；跨包实现 trait 需 `pub(open) trait`；trait 对象写 `&Trait`；
  impl 用 `pub impl Trait for Type with fn method(self)`，多方法分开写多个 impl。
- `moon.pkg` 是 MoonBit 语法而非 JSON；`#export_name` 要求 `pkgtype(kind: "foreign_library")`。
- 生成的 protobuf 结构体字段可变且共享引用：修改语义体要逐字段构造新对象，不能原地改。
- 构造器是位置参数（可选参数除外）；结构体字面量必须写全字段。
- `pub enum` 的构造器跨包只读；JSON 用 `Json::object(...)` 等包装函数。
- UTF-8：`@utf8.decode/encode`；不要用 `Buffer.write_bytes + to_string`。
- `String::trim` 返回 `StringView`；`Array::sort_by` 接受 `(T,T)->Int32`；`Map::keys()/values()` 返回 `Iter`。
- 同包不可重复定义顶层辅助函数；`moon test -p` 用包全路径。
- 空消息编码为 0 字节是合法的（如全默认 protobuf Response），不能当失败。
