# Contributor Guide

用户文档见 `README.md`；AI/自动化说明见 `AGENT.md` 与 `memories/`。

## 提交前

```sh
moon check
moon test
moon test --target js
moon test --target wasm
moon test --target wasm-gc
./scripts/check-toolchain.sh
./scripts/check-generated.sh
./scripts/check-adapter-independence.sh
./scripts/check-components.sh
cd interop && bun test
```

## 代码约定

- 不手改 `generated/`。改 `.proto` 后跑 `./scripts/generate-proto.sh`，再跑
  `./scripts/check-generated.sh`；该脚本会删 tracked `pkg.generated.mbti`，跑完用
  `git checkout -- <deleted>` 恢复。
- 新增 adapter 必须独立成模块，只依赖 proto/core/util-common/同平台 common 与第三方库；
  依赖规则由 `check-adapter-independence.sh` 校验。
- Adapter 只接收已解压字节；解压与格式识别属于 `core/dan-any-core/src/parser`。
- 平台字段放 `OriginRecord.extensions`；标准语义放不下时不得静默丢弃，需写入保真报告。
- 导入结果必须通过 `@validation.validate_record`。

## 命名规范

### 命名空间

| 范畴 | 规则 | 示例 |
|---|---|---|
| MoonBit 模块 | `ani-uni/<module>` | `ani-uni/dan-any-core` |
| npm 包 | `@ani-uni/<package>` | `@ani-uni/dan-any` |
| proto / ID | 产品命名空间 `dan_any` | `dan_any.v3`、`dan_any.adapter.bili-xml` |

### 模块与包

| 类型 | 规则 |
|---|---|
| 协议 | `dan-any-proto` |
| 核心 | `dan-any-core` |
| CLI | `dan-any-cli`（可执行包 `main`） |
| 共享工具 | `dan-any-util-<name>` |
| Adapter | `dan-any-adapter-<platform>-<carrier>[-<source>]` |
| 绑定 | `dan-any-abi`、`dan-any-js`、`dan-any-wasm`、`dan-any-wasm-gc` |
| 组件构建单元 | `dan-any-component-<component>` |

- 模块目录、模块名与适配器 ID 使用小写 kebab-case。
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

- 核心：`@ani-uni/dan-any`（JS）、`@ani-uni/dan-any-wasm`、`@ani-uni/dan-any-wasm-gc`。
- 组件经主包子路径导出，不单独发包：`@ani-uni/dan-any/components/<component>`、
  `@ani-uni/dan-any-wasm/components/<component>`、`@ani-uni/dan-any-wasm-gc/components/<component>`。

## 文档规范

| 文件 | 读者 | 内容 |
|---|---|---|
| `README.md` 及包 README | 用户 | 能力、安装与用法 |
| `CONTRIBUTOR.md` | 人类贡献者 | 提交检查、代码/命名/文档约定 |
| `AGENT.md`、`MEMORY.md`、`memories/` | AI/自动化 | 命令、踩坑、操作事实 |

- 不写日期、决策过程、发布流程或“为什么这样做”的历史说明。
- 代码优先自解释；只有关键、易踩坑处写简短注释。
- 新增文档前先与维护者确认。
