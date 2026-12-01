# dan-any

跨语言弹幕数据与转换框架。以 Protobuf 为规范数据契约，MoonBit 为参考实现，
提供 CLI、JavaScript 与 WebAssembly 绑定。

## 能力

- **Adapter**：将各平台弹幕文件解析为标准 `ImportBatch`（保留原始字节与保真信息）。
- **Transformer**：将标准记录导出为目标格式。
- **统一解析器**：自动解压（gzip/zlib/deflate/brotli）与格式识别；adapter 只处理已解压字节。
- **处理**：校验、去重、相似度、合并、过滤、权重信号（`core/dan-any-core/processing`）。
- **交换格式**：`dan_any.v3.DanmakuBundle` / `ImportBatch`（`proto/dan_any/v3/`）。

支持的平台与格式见 `adapters/`（每个 `adapters/<platform>/<carrier>` 为独立模块）；
第三方 adapter 参考 `templates/adapter-package/`。

## CLI

```sh
moon run cli/src/main -- detect <file>
moon run cli/src/main -- import <file> -o batch.binpb
moon run cli/src/main -- export batch.binpb --adapter dan_any.adapter.bili-xml -o out.xml
```

也可直接通过 moonx 运行：

```sh
moonx ani-uni/dan-any-cli/main@<version> detect <file>
```

`detect` 按文件识别格式；`import` 支持 `--platform`/`--adapter`/`--codec` 指定；
`export` 需要 `--adapter`。`-o` 缺省时输出到 stdout。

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
