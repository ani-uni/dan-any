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
- 形式验证：依赖 protobuf 的包不能开 `proof_enabled`（WhyML 缺 `moonbitlang_protobuf__enum`），
  把纯算术规则下沉到无依赖的 `internal/*` 子包并由生产代码直接调用，再登记到
  `scripts/check-proofs.py`。契约的结果变量不能叫 `end`（WhyML 保留字），逻辑式不支持 `==>`，
  带 `Bytes` 参数的函数会生成为 `ghost`。`moon prove` 会复用 `_build/verif` 的旧结果，
  正式校验走脚本里的独立 `--target-dir`。
- 空消息编码为 0 字节是合法的（如全默认 protobuf Response），不能当失败。
