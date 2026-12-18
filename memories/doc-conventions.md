# 仓库文档与命名规范（AI 速查）

完整规则见 `CONTRIBUTOR.md` 的「命名规范」「文档规范」。要点：

- 文档按读者分三类：`README.md`（用户，不解释 MoonBit/外部知识）、`CONTRIBUTOR.md`（人类贡献者）、
  `AGENT.md`/`MEMORY.md`/`memories/`（AI/自动化）。
- md 不写日期、决策过程、发布流程或“为什么这样做”的历史；代码自解释，关键/易踩坑处才注释。
- 新增文档前先与用户确认。
- 命名空间：MoonBit **全仓库单模块** `ani-uni/dan-any/v3`（子包按目录区分，如 `ani-uni/dan-any/v3/adapters/bili/xml`）、npm JS `@dan-uni/dan-any` 与 WASM `@ani-uni/dan-any`、proto/ID `dan_any`。
- 子包目录：`generated/dan-any-proto/`、`core/<name>/`、`utils/adapter-common/`、`adapters/<platform>/<carrier>/`、`plugins/<name>/`、`bindings/{abi,exports,js,npm-shared,wasm,wasm-gc}/`、`cli/`。
- `AdapterInfo = { id, version, platform, carrier, format_version?, source? }`；`id` 不透明；
  `format_string()` 与模块后缀对应；`source` 仅平台+载体不足时加（`bili-pb-command`/`bili-json-up`/`bili-pb-bstar`，
  而 `animeko-sqlite`、`bili-pb` 的 source 为 None）。
- adapter 与 plugin 经两个 npm 包干净子路径发布：`@dan-uni/dan-any/adapters/<platform>/<format>`、`@ani-uni/dan-any/adapters/<platform>/<format>` 等。
