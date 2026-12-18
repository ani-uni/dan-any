# Memory Index

- [MoonBit 工具链](memories/moonbit-toolchain.md) — 版本锁定、单模块代码生成、漂移检查、四目标测试
- [MoonBit 易踩坑](memories/moonbit-pitfalls.md) — 语法/工具链限制，写码前必读
- [Adapter 约定](memories/adapter-conventions.md) — 独立模块、无解压、保真、扩展载荷、验证
- [CLI 与组件](memories/cli-and-components.md) — CLI 入口、组件 ABI、`client.use` 适配器/插件注册规则、包坐标
- [文档与命名规范](memories/doc-conventions.md) — README/CONTRIBUTOR/AGENT 分工、md 禁项、单模块与双 npm 包命名规则
- [流式与并行边界](memories/streaming-parallel-design.md) — 会话 oneof 路径、native 线程不用闭包捕获、JS 宿主 parallel.ts / WASM 实例池、流式内存边界诚实标注
- [字节路径与合并进度](memories/byte-path-merge-progress.md) — importBytes/batchSummary/projectBatch、合并分片 job、progressStepUnits auto、heatmap 自动粒度、detect 排序边界
