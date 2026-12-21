# Agent Guide

面向在本仓库工作的 AI/自动化。先读 `MEMORY.md` 与 `memories/`；用户文档见 `README.md`，
人类贡献者文档见 `CONTRIBUTOR.md`。

## 常用命令

```sh
./scripts/generate-code.sh          # 生成全部自动生成代码（不入库），任何构建/测试前先跑
moon check
python3 scripts/check-proofs.py    # 冷启动验证，登记关键生产函数，需 SMT 求解器
moon test --target native $(find core adapters plugins cli utils bindings/abi -name moon.pkg -exec dirname {} \;)
moon test --target js|wasm|wasm-gc
./scripts/check-toolchain.sh
./scripts/check-generated.sh
./scripts/check-adapter-independence.sh
./scripts/check-exports.sh
./scripts/check-lite-sync.sh
(cd interop && vp install && vp test)
node scripts/bench.mjs              # Full vs Lite 性能与体积基准（先跑 ./scripts/build-npm.sh）
```

构建：`./scripts/build-npm.sh`（两个 npm 包）、`./scripts/build-cli.sh`、
`./scripts/build-js.sh`、`./scripts/build-wasm.sh`、`./scripts/build-exports.sh`。构建脚本会先自动生成代码。

npm 依赖用 `vp install` / `vp add` 管理（pnpm）；直接运行 TS/JS 脚本用
`vpx <file>`（例如 `vpx scripts/wasm-abi-driver.mjs`）。

Git hooks（`.vite-hooks/`）在 `pre-commit` / `post-merge` / `post-rewrite` / 切分支
`post-checkout` 自动跑 `generate-code.sh`；`DAN_ANY_SKIP_CODEGEN=1` 跳过。CI 跑
`./scripts/ci.sh`。

## 硬性规则

- 不手改 `generated/`；改 `.proto` 后跑 `./scripts/generate-proto.sh` 与 `./scripts/check-generated.sh`。
- 修改 adapter 后跑四目标测试（native/js/wasm/wasm-gc）。
- **Full ↔ Lite 同步硬门禁**：新增/删改 Full 适配器或修改字段解析/导出语义、`weight-formula` 点赞键时，必须同步更新 `core/dan-any-lite/`（`adapters/` 与 `exporters/`；JSON 适配器须同时更新 `json_bytes_*` 与 `json_js*`），并通过 `./scripts/check-lite-sync.sh`、`interop/lite-parity.test.ts` 与 `interop/lite-bundle.test.ts`。`bindings/lite/` 为受 git 追踪的独立轻量入口，禁止放入被 `.gitignore` 忽略的 `bindings/exports/`。
- adapter 只接收已解压字节；解压与识别在 `core/dan-any-core/src/parser`。
- JS 包 `client.use(...)` 对适配器组件从 `component_info()` 自动推导 ID；插件组件无 `component_info`，注册时必须传 `{ id: plugin.PLUGIN_ID, component: plugin.component }`。
- 新增文档前先与用户确认；文档只允许 `README.md`（用户）、`CONTRIBUTOR.md`（人类贡献者）、
  `AGENT.md`/`MEMORY.md`/`memories/`（AI）；每个 adapter/plugin 目录下的字段 README 属于用户文档。
- 文档不写日期、决策过程、发布流程或“为什么这样做”的历史；约束写进注释或 `memories/`。
- **命名与文档规范以 `CONTRIBUTOR.md` 为准**（命名空间、模块名、AdapterInfo、组件子路径、文档分类）；
  AI 速查见 `memories/doc-conventions.md`。

## 记忆

`MEMORY.md` 是索引；`memories/` 每个文件一条可复用事实。更新代码行为时同步更新相关记忆。
