# Contributor Guide

用户文档见 `README.md`；AI/自动化说明见 `AGENT.md` 与 `memories/`。

## 提交前

```sh
./scripts/generate-code.sh         # 自动生成代码不入库，提交前/构建前先跑
moon check
moon test
moon test --target js
moon test --target wasm
moon test --target wasm-gc
./scripts/check-toolchain.sh
./scripts/check-generated.sh
./scripts/check-adapter-independence.sh
./scripts/check-exports.sh
(cd interop && vp install && vp test)
(cd bindings/js && vp check && vp pack)
(cd bindings/wasm && vp check && vp pack)
```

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

## 命名规范

### 命名空间

| 范畴 | 规则 | 示例 |
|---|---|---|
| MoonBit 模块 | 全仓库单模块 `ani-uni/dan-any`，按目录区分子包 | `ani-uni/dan-any/adapters/bili/xml` |
| npm 包 | `@ani-uni/<package>` | `@ani-uni/dan-any` |
| proto / ID | 产品命名空间 `dan_any` | `dan_any.v3`、`dan_any.adapter.bili-xml` |

### 模块与包

全仓库只有一个 MoonBit 模块 `ani-uni/dan-any`；所有协议、核心、适配器、插件、
绑定与 CLI 都是该模块下的子包，按目录分层：

| 目录 | 子包路径前缀 |
|---|---|
| `generated/dan-any-proto/` | `ani-uni/dan-any/generated/dan-any-proto/src/...` |
| `core/` | `ani-uni/dan-any/core/<name>/src/...` |
| `adapters/<platform>/<carrier>/` | `ani-uni/dan-any/adapters/<platform>/<carrier>/src/...` |
| `plugins/<name>/` | `ani-uni/dan-any/plugins/<name>/src/...` |
| `bindings/<target>/` | `ani-uni/dan-any/bindings/<target>/src/...` |
| `cli/` | `ani-uni/dan-any/cli/src/main` |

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
- 兼容格式保留上游 package 名（如 `danuni.danmaku.v1`、`bilibili.community.service.dm.v1`）。

### npm 产物

- JS：`@dan-uni/dan-any`（vite-plus 打包，TS 友好对象 API）。
- WASM：`@ani-uni/dan-any`（同一 API，初始化异步）。
- 两者都以干净路径导出子包：`./core/<name>`、`./adapters/<platform>/<format>`、
  `./plugins/<name>`、`./adapters/all`（显式注册表，主入口不自动加载）、`./gen/*`。
- 子包清单 `scripts/exports-manifest.tsv`；薄包装由 `scripts/generate-exports.py` 生成，
  构建 `scripts/build-exports.sh`，一致性检查 `scripts/check-exports.sh`。
- MoonBit 产物先构建到 `bindings/{js,wasm}/moonbit-dist/`，`vp pack` 输出 `dist/`。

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
