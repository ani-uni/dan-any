# MoonBit 工具链

- 版本锁定：`scripts/toolchain-versions.env`；校验：`./scripts/check-toolchain.sh`。
- 生成：`./scripts/generate-proto.sh`（protoc + protoc-gen-mbt + `moonbitlang/protobuf`）。
  生成后脚本会把包路径改写为单模块子包路径、修正 `abi/v1` 对 `parser/v1` 的 `@parserproto` 别名，
  并删除 `generated/dan-any-proto/moon.mod` 以保持全仓库单模块。
- 漂移：`./scripts/check-generated.sh`（以当前 `generated/` 为基线重生成并比对，忽略 `pkg.generated.mbti`）。
  `generated/` 与 `*.mbti` 均不入库，提交前与构建前由 `./scripts/generate-code.sh` 统一生成。
- `moon prove <包路径>` 用于局部验证，`python3 scripts/check-proofs.py` 校验关键生产契约与各包证明报告。
- 测试目标：`native`、`js`、`wasm`、`wasm-gc`。显式指定后端；Native 按包运行，范围见 `scripts/ci.sh`。
- TS 互操作代码生成：`./scripts/generate-interop-ts.sh`（全部 proto → `interop/gen`），
  之后 `cd interop && vp install && vp test`。
