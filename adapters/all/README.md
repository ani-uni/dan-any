# 全体内置适配器注册表

本模块把仓库内全部内置 adapter/transformer 静态登记到一个 `@adapter_api.Registry`，供 CLI 静态链接（`make_registry()`）。本模块不是某个平台的 adapter，也不定义字段表；字段含义看各平台格式目录下的 README。

当前注册表包含 **38 个 adapter** 与 **35 个 transformer**（以下每行按注册名列出，带 T 者同时注册了 transformer）：

| 模块（注册名） | adapter | transformer |
|---|---|---|
| 5dm-json | ✓ | ✓ |
| aiyifan-json | ✓ | ✓ |
| animeko-json | ✓ | ✓ |
| animeko-sqlite | ✓ | — |
| artplayer-json | ✓ | ✓ |
| baha-json | ✓ | ✓ |
| bili-json-up | ✓ | — |
| bili-pb-bstar | ✓ | ✓ |
| bili-pb-command | ✓ | — |
| bili-pb | ✓ | ✓ |
| bili-xml | ✓ | ✓ |
| danuni-v2-json | ✓ | ✓ |
| danuni-v2-pb | ✓ | ✓ |
| danuni-v3-bundle | ✓ | ✓ |
| ddplay-json | ✓ | ✓ |
| dongmanguo-json | ✓ | ✓ |
| dplayer-json | ✓ | ✓ |
| generic-ass | ✓ | ✓ |
| generic-delimited | ✓ | ✓ |
| hanjutv-json | ✓ | ✓ |
| hongguo-json | ✓ | ✓ |
| iqiyi-pb | ✓ | ✓ |
| iqiyi-xml | ✓ | ✓ |
| jiongciyuan-json | ✓ | ✓ |
| lanerc-json | ✓ | ✓ |
| leshi-json | ✓ | ✓ |
| maiduidui-json | ✓ | ✓ |
| mgtv-json | ✓ | ✓ |
| migu-json | ✓ | ✓ |
| renren-json | ✓ | ✓ |
| sohu-json | ✓ | ✓ |
| tencent-json | ✓ | ✓ |
| tencent-pb | ✓ | ✓ |
| tucao-xml | ✓ | ✓ |
| vod-json | ✓ | ✓ |
| xigua-json | ✓ | ✓ |
| xigua-pb | ✓ | ✓ |
| youku-json | ✓ | ✓ |

无 transformer 的三个只读来源：`animeko-sqlite`、`bili-json-up`、`bili-pb-command`。新增平台实现后须在此注册，CLI 才能通过 `--to` / `--from` 使用。
