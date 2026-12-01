# dan-any

跨语言弹幕数据与转换框架。以 Protobuf 为规范数据契约，MoonBit 为参考实现，
提供 CLI、JavaScript 与 WebAssembly 绑定。

## 能力

- **Adapter**：将各平台弹幕文件解析为标准 `ImportBatch`（保留原始字节与保真信息）。
- **Transformer**：将标准记录导出为目标格式。
- **统一解析器**：自动解压（gzip/zlib/deflate/brotli）与格式识别；adapter 只处理已解压字节。
- **处理**：校验、去重、相似度、合并、过滤、权重信号（`core/dan-any-core/processing`）。
- **直接转换**：输入文件 → 自动/指定 adapter → ImportBatch → 指定输出 adapter（`core/dan-any-converter`）。
- **Curation 插件**：跨来源 ID 匹配与时间轴对齐建议（`plugins/curation`）；不做合并/过滤/去重。
- **Ad-offset 插件**：renren 等源的前置广告时长补偿（负时间丢弃并出报告，`plugins/ad-offset`）。
- **Detaolu 插件**：黑/白名单、时间窗相似聚类与代表记录，支持按权重过滤（`plugins/detaolu`）。
- **权重公式插件**：从信号扩展按配置计算 0..1 权重（`plugins/weight-formula`）。
- **交换格式**：`dan_any.v3.DanmakuBundle` / `ImportBatch`（`proto/dan_any/v3/`）。

支持的平台与格式见 `adapters/`（每个 `adapters/<platform>/<carrier>` 为独立子包）；
CLI 静态链接 `adapters/all` 中的全体内置 adapter。第三方 adapter 参考 `templates/adapter-package/`。

## CLI

```sh
moon run cli/src/main -- detect <file>
moon run cli/src/main -- import <file> -o batch.binpb
moon run cli/src/main -- export batch.binpb -o out.xml
moon run cli/src/main -- export batch.binpb --adapter dan_any.adapter.bili-xml -o out.xml
moon run cli/src/main -- convert in.xml --from auto --to dan_any.adapter.danuni-v2-json -o out.json
```

也可直接通过 moonx 运行：

```sh
moonx ani-uni/dan-any/cli/src/main@<version> detect <file>
```

`detect` 按文件识别格式；`import` 支持 `--platform`/`--adapter`/`--codec` 指定；
`export` 未指定 `--adapter`（或指定 `auto`）时按 ImportBatch 来源自动选择输出 adapter；
也可显式指定 adapter。`-o` 缺省时输出到 stdout。

`convert` 直接把输入文件转成目标格式；`--to` 指定输出 adapter（也接受 transformer id / 裸 slug）。
`--from` 选择输入 adapter：`auto`（全量检测）、`platform:<平台>`（平台内检测）、
`group:id1,id2`（给定组内检测，按顺序优先）或直接写 adapter id；缺省按 `auto`
（提供 `--platform` 时按 `platform:<平台>`）。

## JavaScript

```sh
./scripts/build-js.sh           # → bindings/js/dist（ESM + TypeScript 声明）
```

```js
import { dan_any_detect, dan_any_import, dan_any_register_component } from "@ani-uni/dan-any";
```

输入/输出为 protobuf 二进制（`dan_any.abi.v1.Request` / `Response`）。
adapter 以组件形式加载，组件作为主包子路径导入：

```js
import * as bili from "@ani-uni/dan-any/components/bili-xml";
dan_any_register_component("dan_any.adapter.bili-xml", (payload) => {
  const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
  return bili.component_import(payload.subarray(4 + view.getUint32(0, false)));
});
```

## WebAssembly

```sh
./scripts/build-wasm.sh         # → bindings/wasm/dist/dan-any.wasm
./scripts/build-components.sh   # → bindings/components/dist/<name>/
```

加载器与导出函数见 `bindings/wasm/loader.mjs`、`bindings/wasm/README.md`。
WASM-GC 产物由 `moon build --target wasm-gc --release` 生成。

## 贡献

见 `CONTRIBUTOR.md`。

## 许可

`LGPL-3.0-or-later`
