# Agent Guide

面向在本仓库工作的 AI/自动化。先读 `MEMORY.md` 与 `memories/`；用户文档见 `README.md`，
人类贡献者文档见 `CONTRIBUTOR.md`。

## 常用命令

```sh
moon check
moon test                          # native
moon test --target js|wasm|wasm-gc
./scripts/check-toolchain.sh
./scripts/check-generated.sh
./scripts/check-adapter-independence.sh
./scripts/check-components.sh
cd interop && bun test
```

构建：`./scripts/build-cli.sh`、`./scripts/build-js.sh`、`./scripts/build-wasm.sh`、
`./scripts/build-components.sh`。

## 硬性规则

- 不手改 `generated/`；改 `.proto` 后跑 `./scripts/generate-proto.sh` 与 `./scripts/check-generated.sh`。
- 修改 adapter 后跑四目标测试（native/js/wasm/wasm-gc）。
- adapter 只接收已解压字节；解压与识别在 `core/dan-any-core/src/parser`。
- 新增文档前先与用户确认；文档只允许 `README.md`（用户）、`CONTRIBUTOR.md`（人类贡献者）、
  `AGENT.md`/`MEMORY.md`/`memories/`（AI）；每个 adapter/plugin 目录下的字段 README 属于用户文档。
- 文档不写日期、决策过程、发布流程或“为什么这样做”的历史；约束写进注释或 `memories/`。
- **命名与文档规范以 `CONTRIBUTOR.md` 为准**（命名空间、模块名、AdapterInfo、组件子路径、文档分类）；
  AI 速查见 `memories/doc-conventions.md`。

## 记忆

`MEMORY.md` 是索引；`memories/` 每个文件一条可复用事实。更新代码行为时同步更新相关记忆。
