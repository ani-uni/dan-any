# Contributor Guide

用户文档见 `README.md`；AI/自动化说明见 `AGENT.md` 与 `memories/`。

## 提交前

完整检查运行 `./scripts/ci.sh`。单独验证时，先生成代码；正式检查需要 PATH 中有 Z3、CVC5 或 Alt-Ergo。

```sh
./scripts/generate-code.sh
moon check
moon prove core/dan-any-core/src/time   # 按包调试
python3 scripts/check-proofs.py         # 独立构建目录，检查证明结果和必需契约
moon test --target native $(find core adapters plugins cli utils bindings/abi -name moon.pkg -exec dirname {} \;)
moon test --target js
moon test --target wasm
moon test --target wasm-gc
./scripts/check-toolchain.sh
./scripts/check-generated.sh
./scripts/check-adapter-independence.sh
./scripts/build-npm.sh
(cd interop && vp install && vp test)
```

`moon prove` 只验证声明的契约，不覆盖未标注的调用方、宿主 FFI 或第三方实现。
新增关键契约时在 `scripts/check-proofs.py` 的 `REQUIRED` 中登记包路径和生产函数名，
并用入口测试覆盖参数转换及前置条件。

自动生成的代码（`generated/`、`*.mbti`、`interop/gen/`、`bindings/exports/`、
`bindings/*/src/ts/exports/`、`bindings/npm-shared/src/gen/`、`moonbit-dist/`、`dist/`）
全部不入库，由 `./scripts/generate-code.sh` 重新生成。

Git hooks（`.vite-hooks/`，`vp hooks enable` 安装）会在 `pre-commit`、`post-merge`、
`post-rewrite`、切分支的 `post-checkout` 自动运行 `generate-code.sh`；`DAN_ANY_SKIP_CODEGEN=1`
可跳过。首次 clone 后先跑一次 `./scripts/generate-code.sh`（或 `vp install` 触发 `prepare`）。
CI 直接运行 `./scripts/ci.sh`（先生成代码，再跑全部检查）。

npm 依赖与脚本统一用 `vp`（pnpm）：`vp install` / `vp add` / `vp run <script>`；
直接运行 TS/JS 脚本用 `vpx <file>`。测试用 `vp test`（vitest）。

## 代码约定

- 不手改 `generated/`。改 `.proto` 后跑 `./scripts/generate-proto.sh`，再跑
  `./scripts/check-generated.sh` 确认可复现。生成物与 `*.mbti` 均不入库。
- 新增 adapter 必须是独立子包，只依赖 proto/core/util-common/同平台 common 与第三方库；
  依赖规则由 `check-adapter-independence.sh` 校验。
- Adapter 只接收已解压字节；解压与格式识别属于 `core/dan-any-core/src/parser`。
- 平台字段放 `OriginRecord.extensions`；标准语义放不下时不得静默丢弃，需写入保真报告。
- 导入结果必须通过 `@validation.validate_record`。
- **Full ↔ Lite 同步约束**：新增、删改适配器、调整核心字段映射（时间/位置/颜色/渐变/字号/透明度/发送时间/作者/正文/导出格式）或增改 `weight-formula` 的 `like_count_specs` 时，必须在同一次变更中同步更新 `core/dan-any-lite/`（导入、导出、检测，JSON 载体同步更新字节扫描与 JS 宿主 FFI 两条路径），并通过 `./scripts/check-lite-sync.sh`、`interop/lite-parity.test.ts` 与 `interop/lite-bundle.test.ts`。构建流（`scripts/build-npm.sh`、`scripts/ci.sh` 与 npm 发布工作流）已内置这些门禁。

## 命名规范

### 命名空间

| 范畴 | 规则 | 示例 |
|---|---|---|
| MoonBit 模块 | 全仓库单模块 `ani-uni/dan-any/v3`，按目录区分子包 | `ani-uni/dan-any/v3/adapters/bili/xml` |
| npm 包 | JS `@dan-uni/dan-any`；WASM `@ani-uni/dan-any` | `@dan-uni/dan-any`、`@ani-uni/dan-any` |
| proto / ID | 产品命名空间 `dan_any` | `dan_any.v3`、`dan_any.adapter.bili-xml` |

### 模块与包

全仓库只有一个 MoonBit 模块 `ani-uni/dan-any/v3`；所有协议、核心、适配器、插件、
绑定与 CLI 都是该模块下的子包，按目录分层：

| 目录 | 子包路径前缀 |
|---|---|
| `generated/dan-any-proto/` | `ani-uni/dan-any/v3/generated/dan-any-proto/src/...` |
| `core/` | `ani-uni/dan-any/v3/core/<name>/src/...` |
| `adapters/<platform>/<carrier>/` | `ani-uni/dan-any/v3/adapters/<platform>/<carrier>/src/...` |
| `plugins/<name>/` | `ani-uni/dan-any/v3/plugins/<name>/src/...` |
| `bindings/<target>/` | `ani-uni/dan-any/v3/bindings/<target>/src/...` |
| `cli/` | `ani-uni/dan-any/v3/cli/src/main` |

- 模块目录、子包路径与适配器 ID 使用小写 kebab-case。
- Adapter 内部子包沿用现有命名（`common` / `xml` / `pb` / `json` / `v2json` / `v2pb` / `v3bundle`）。
- `source` 仅在平台 + 载体不足以区分时追加，且与模块名后缀一一对应：
  - `bili-pb-command` → `platform=bili`、`carrier=pb`、`source=command`
  - `bili-pb-bstar` → `platform=bili`、`carrier=pb`、`source=bstar`
  - `bili-json-up` → `platform=bili`、`carrier=json`、`source=up`
  - `animeko-sqlite` → `platform=animeko`、`carrier=sqlite`、`source=None`（`sqlite` 已表达清楚）
  - `bili-pb` → `platform=bili`、`carrier=pb`、`source=None`

### Adapter 元信息

`AdapterInfo` 字段：

```moonbit
{ id, version, platform, carrier, format_version?, source? }
```

- `id` 是不透明唯一标识，调用方不解析；平台/载体/版本/来源一律从结构化字段读取。
- `format_string()` 生成 `platform[.format_version].carrier[.source]`，必须与模块名后缀对应。
- Adapter ID 形如 `dan_any.adapter.<slug>`，slug 与模块名后缀一致（`bili-xml`、`bili-pb-command`、`bili-pb-bstar`）。

### 协议标识

- 核心数据：`dan_any.v3`；ABI：`dan_any.abi.v1`；解析器：`dan_any.parser.v1`。
- 交换类型 `dan_any.v3.DanmakuBundle`（`proto/dan_any/v3/bundle.proto`）与插件清单
  `PluginManifest`（`proto/dan_any/v3/plugin.proto`）是跨语言共用契约；调用方不解析 adapter id。
- 兼容格式保留上游 package 名（如 `danuni.danmaku.v1`、`bilibili.community.service.dm.v1`）。

### npm 产物

- JS：`@dan-uni/dan-any`（vite-plus 打包，TS 友好对象 API）。
- WASM：`@ani-uni/dan-any`（同一 API，初始化异步）。组件都在 `full` 组合包里：ABI 分发 +
  全部组件薄包装链成一个模块，对外是 9 个标量 ABI（含 `u32` 批量读写），由 `scripts/generate-exports.py` 一并生成，
  `scripts/build-wasm.sh` 构建到 `bindings/wasm/moonbit-dist/full/`（wasm-gc 与线性内存各一个文件）。
- 实时轻量入口（`./lite`）：由 `core/dan-any-lite/` 与 `bindings/lite/src/api` 独立构建，不依赖 `dan-any-core` 或 `@bufbuild/protobuf`。`scripts/build-wasm.sh` 构建到 `bindings/wasm/moonbit-dist/lite/dan-any-lite.{gc.,}wasm`，`scripts/build-js.sh` 构建到 `bindings/js/moonbit-dist/lite/api.js`；双包均通过 `./lite` 子路径导出，由 `scripts/check-lite-sync.sh` 与 `interop/lite-{parity,bundle}.test.ts` 强制与 Full 语义和体积预算保持同步。
- 两者都以干净路径导出子包：`./lite`、`./core/<name>`、`./adapters/<platform>/<format>`、
  `./adapters/catalog`（由 `scripts/packages-manifest.json` 生成的适配器元信息清单）、
  `./adapters/all`（发行包包含全量适配器的可用性标记，不导出注册表数组）、
  `./plugins/<name>`、`./plugins/all`、`./gen/*`。
- JS 侧 `client.use(...)` 对适配器组件通过 `component_info()` 自动推导 ID；插件组件不导出
  `component_info()`，通过 `client.use()` 注册插件时须传 `{ id: plugin.PLUGIN_ID, component: plugin.component }`。
- 子包清单 `scripts/packages-manifest.json`（core / plugins / adapters / adaptersAll 的 npm 路径、
  MoonBit 包、adapter id、展示名、扩展名、MIME、canExport）是子路径导出的单一来源；薄包装由
  `scripts/generate-exports.py`、子路径 TS 入口由 `scripts/generate-export-ts.py` 生成
  （`plugins/all` 不在清单里，按清单中的插件行生成），构建 `scripts/build-exports.sh`
  （只有 JS 目标，WASM 包没有逐包产物），一致性检查 `scripts/check-exports.sh`。
- MoonBit JS 产物先构建到 `bindings/js/moonbit-dist/`，`vp pack` 输出 `dist/`。
- detect 的进度有两个生产者：核心 `detect_candidates`（CLI 与直接用 core 的路径，逐适配器写 DETECT 状态）
  与客户端 `detect` 编排（JS/WASM 绑定，逐适配器调用 `<id>:detect` 并发布 processed/total + componentId）。
  适配器必须实现真实的 `detect`（结构判定），不得在 detect 内部用试导入伪装；只有 detect 组件缺失时，
  上层调用方（客户端编排）才回退到试导入。
- 适配器/插件包的 `warnings` 关闭 `unused_error_type`：分片会话（`ExportSession` / `PluginSession`）统一声明
  `raise` 以便生成包装层一致地 `try` 调用，个别实现的错误分支为空时会提示「未使用」。`core/.../progress`
  关闭 `unused_package`：`@env` 只在 native/js 的时钟文件里使用（wasm 目标零导入）。
- 进度统一为 `proto/dan_any/v3/progress.proto`（操作 / 阶段 / 处理流程 / 计数 / 身份）。
  MoonBit 侧只有 `core/dan-any-core/src/progress` 一份状态；JS 回调与 WASM 快照是同一状态的视图。
  ABI 用 `Request.want_progress` 控制是否在响应里带 `progress_state`（裸 ABI 默认不带，逐字节比较不受影响）；
  `Request`/`Response` 的 payload 均为 `oneof`，`Response.status` 用非负枚举 `AbiStatus`（0..7，无负状态码）。
  长调用分片用 `job_budget_units` 与 `JobStart` / `JobStep` / `JobAbort`（`JobStart.target` 为 `oneof`），
  可分片组件提供 `<Transformer>ExportSession`（`step(budget) -> ExportStep`），插件用 `<Stem>PluginSession`
  （`new(PluginRequest)` + `step(budget) -> ExportStep`，Done 的字节是编码后的 PluginResponse），
  由生成器从 `.mbti` 自动发现并导出 `component_export_job/step/abort` 或
  `component_call_job/step/abort`。没有会话的组件保持单次调用，只报边界快照。
- WASM 包里 `.wasm` 的路径只出现在 `bindings/wasm/src/ts/full-loader.ts` 的
  `new URL("<字面量>", import.meta.url)` 中，相对 `dist/` 根目录；字面量必须保持内联写法
  （打包器据此识别资源），含字面量的模块必须留在 `dist/` 根下。`interop/wasm-source.test.ts`
  的路径守护断言这两点。

## 文档规范

| 文件 | 读者 | 内容 |
|---|---|---|
| `README.md` 及包 README | 用户 | 能力、安装与用法 |
| `CONTRIBUTOR.md` | 人类贡献者 | 提交检查、代码/命名/文档约定 |
| `AGENT.md`、`MEMORY.md`、`memories/` | AI/自动化 | 命令、踩坑、操作事实 |

- 不写日期、决策过程、发布流程或“为什么这样做”的历史说明。
- 代码优先自解释；只有关键、易踩坑处写简短注释。
- 已在 README 说明的字段/语义不在源码或 proto 注释里重复；注释只写 README 覆盖不到的非显然约束。
- 每个 adapter/plugin 目录必须有一份 README，字段表按源格式字段 → v3 映射、扩展载荷、导出与有损标记组织。
- 新增文档前先与维护者确认。
