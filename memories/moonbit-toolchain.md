# MoonBit 工具链

- 版本锁定：`scripts/toolchain-versions.env`；校验：`./scripts/check-toolchain.sh`。
- 生成：`./scripts/generate-proto.sh`（protoc + protoc-gen-mbt + `moonbitlang/protobuf`）。
  生成后 `generate-proto.sh` 会向 `generated/dan-any-proto/moon.mod` 注入 `license`/`repository`。
- 漂移：`./scripts/check-generated.sh`。该脚本会删除 tracked `pkg.generated.mbti`，
  跑完用 `git checkout -- <deleted>` 恢复。
- 测试目标：`native`（默认）、`js`、`wasm`、`wasm-gc`。CI/提交前四目标都要过。
- TS 互操作代码生成：`./scripts/generate-interop-ts.sh`（全部 proto → `interop/gen`），
  之后 `cd interop && bun install && bun test`。
