# dan-any Conformance Suite（v1）

> 跨语言、跨运行时的固定测试向量。JS/WASM 绑定与外部语言实现应复用同一组向量。
> MoonBit 参考实现：`core/dan-any-core`；TS 独立实现：`interop/lib/canonical.ts`。

## 向量文件

| 文件 | 内容 | 规范来源 |
|---|---|---|
| `vectors/digest.json` | Semantic Digest v1 固定向量（min / full / gradient） | `core/dan-any-core/src/digest/semantic.mbt` 头注释 |
| `vectors/origin_id.json` | OriginID v1（含平台规范化、跨 domain 区分） | `core/dan-any-core/src/identity/identity.mbt` |
| `vectors/time.json` | 十进制秒 → 毫秒（精确解析、半值远离零、非法/溢出） | `core/dan-any-core/src/time/time.mbt` |
| `vectors/abi.json` | ABI 版本、状态码、导出面、操作清单 | `proto/dan_any/abi/v1/abi.proto` + `bindings/wasm/README.md` |

## 使用方式

- **TS / Node**：`cd interop && vp test vectors.test.ts`（读取本目录 JSON，用独立实现复算）。
- **MoonBit**：`moon test`（`digest` / `identity` / `time` 包的测试断言同一组固定值）。
- **外部语言**：读取 JSON，按各文件 `spec` 字段描述的规范实现，输出必须逐字节一致。

## 向量格式

### digest.json

```json
{
  "spec": "dan_any:content:v1",
  "cases": [
    {
      "name": "min",
      "input": {
        "position_ms": 1000, "duration_ms": null, "author": null,
        "placement": 0, "font": null, "gradient": null, "tags": [],
        "content": { "kind": "text", "text": "hi" },
        "send_time": null
      },
      "sha256": "b53616f9…"
    }
  ]
}
```

- `tags` 故意乱序：实现必须先升序去重再编码。
- `gradient` 非空时按 0x0C 段编码（stops + position_permille + angle_deg）。
- 输入编码细节见 `semantic.mbt` 头注释（BEGIN/字段 tag/presence/END）。

### origin_id.json

`input` 字段：`platform`（trim + ASCII 小写）、`danmaku_id`、`media_id`、`author_id`；
编码顺序固定为 platform → danmaku_id → media_id → author_id（各自 u32_be 长度前缀 + UTF-8）。

### time.json

`input` 为十进制秒字符串；`ms` 为期望毫秒，超过 JS 安全整数范围时用十进制字符串表示，非法输入或舍入后超过 `Int64` 上限时为 `null`。
规则：不接受负号/指数/空白；整数部分至少 1 位；第 4 位小数 ≥5 进位（半值远离零）。

## 新增向量

1. 在对应 JSON 的 `cases` 追加用例；
2. 在 MoonBit 测试中追加同一固定值断言；
3. `cd interop && vp test vectors.test.ts` 与 `moon test` 都必须通过。
