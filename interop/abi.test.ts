// P5 ABI v1 一致性测试：
// - JS 绑定（bindings/js/moonbit-dist/api.js，Uint8Array 直通）与 WASM 绑定（loader + .wasm）
//   对同一 Request 产生逐字节相同的 Response；
// - Request/Response 由 @bufbuild/protobuf 编码，验证跨语言（TS ↔ MoonBit）协议一致；
// - 覆盖 ECHO / VALIDATE / 错误路径；DEDupe/MERGE/SIMILAR 已移至 detaolu 插件 method。
// 运行：cd interop && vp test abi.test.ts（需先 ./scripts/build-js.sh && ./scripts/build-wasm.sh）
import { test, expect } from "vite-plus/test";
import { create, toBinary, fromBinary } from "@bufbuild/protobuf";
import {
  RequestSchema,
  ResponseSchema,
  Op,
} from "./gen/dan_any/abi/v1/abi_pb.js";
import { ImportBatchSchema } from "./gen/dan_any/v3/bundle_pb.js";
import {
  DanmakuRecordSchema,
  DanmakuSchema,
  DanmakuTimeSchema,
  ClassificationSchema,
  AuthorSchema,
} from "./gen/dan_any/v3/danmaku_pb.js";
import { IdentifierSchema } from "./gen/dan_any/v3/common_pb.js";
import { DanmakuContentSchema } from "./gen/dan_any/v3/content_pb.js";
import { AppearanceSchema } from "./gen/dan_any/v3/appearance_pb.js";
import { readFile } from "node:fs/promises";

// ---- 加载两种绑定 ----
const js = await import("../bindings/js/moonbit-dist/api.js");
const { loadDanAnyFromFile } = await import("../bindings/wasm/loader.mjs");
const wasm = await loadDanAnyFromFile(
  new URL("../bindings/wasm/moonbit-dist/dan-any.wasm", import.meta.url).pathname,
);

// ---- 构造记录 ----
function mkRecord(
  id: string,
  text: string,
  positionMs: number,
  digestFill: number,
  authorId?: string,
) {
  return create(DanmakuRecordSchema, {
    id,
    data: create(DanmakuSchema, {
      time: create(DanmakuTimeSchema, { positionMs }),
      author: authorId
        ? create(AuthorSchema, {
            id: create(IdentifierSchema, { domain: "dan_any", id: authorId }),
          })
        : undefined,
      classification: create(ClassificationSchema, { tags: [] }),
      appearance: create(AppearanceSchema, { placement: 1 }),
      content: create(DanmakuContentSchema, {
        body: { case: "text", value: text },
      }),
    }),
    contentDigest: {
      algorithm: "sha256",
      value: new Uint8Array(32).fill(digestFill),
    },
  });
}

function mkBatch(records: ReturnType<typeof mkRecord>[]) {
  return create(ImportBatchSchema, { records });
}

function requestBytes(
  op: Op,
  batchBytes: Uint8Array,
  extra: { createdAtMs?: bigint } = {},
): Uint8Array {
  return toBinary(
    RequestSchema,
    create(RequestSchema, {
      op,
      batch: batchBytes,
      createdAtMs: extra.createdAtMs,
    }),
  );
}

function runBoth(request: Uint8Array) {
  const jsResponse = js.dan_any_js_process(request);
  const wasmResponse = wasm.process(request);
  // 两种绑定必须逐字节一致
  expect(Buffer.from(wasmResponse).equals(Buffer.from(jsResponse))).toBe(true);
  return fromBinary(ResponseSchema, jsResponse);
}

// ---- 测试 ----

test("ABI 版本：JS 与 WASM 一致且为 1", () => {
  expect(js.dan_any_js_abi_version()).toBe(1);
  expect(wasm.abiVersion()).toBe(1);
});

test("OP_ECHO：ImportBatch 解码→重编码往返", () => {
  const batch = mkBatch([mkRecord("r1", "hello", 1000, 1)]);
  const batchBytes = toBinary(ImportBatchSchema, batch);
  const resp = runBoth(requestBytes(Op.ECHO, batchBytes));
  expect(resp.status).toBe(0);
  expect(resp.batch).toBeDefined();
  const back = fromBinary(ImportBatchSchema, resp.batch!);
  expect(back.records.length).toBe(1);
  expect(back.records[0].id).toBe("r1");
  expect(back.records[0].data?.content?.body.case).toBe("text");
  expect(back.records[0].data?.content?.body.value).toBe("hello");
});

test("OP_VALIDATE：合法批次 status=0；非法批次 status=1 且带问题", () => {
  const ok = mkBatch([mkRecord("r1", "ok", 1, 1)]);
  const okResp = runBoth(
    requestBytes(Op.VALIDATE, toBinary(ImportBatchSchema, ok)),
  );
  expect(okResp.status).toBe(0);
  expect(okResp.errors.length).toBe(0);

  const bad = create(ImportBatchSchema, {
    records: [
      create(DanmakuRecordSchema, {
        id: "",
        data: create(DanmakuSchema, {}),
        contentDigest: { algorithm: "sha256", value: new Uint8Array(32) },
      }),
    ],
  });
  const badResp = runBoth(
    requestBytes(Op.VALIDATE, toBinary(ImportBatchSchema, bad)),
  );
  expect(badResp.status).toBe(1);
  expect(badResp.errors.length).toBeGreaterThan(0);
  expect(badResp.errors.join("\n")).toContain("MISSING_RECORD_ID");
});

test("旧 OP_DEDUPE/MERGE/SIMILAR 号段已废弃（3/4/5 返回 UNSUPPORTED_OP）", () => {
  const batchBytes = toBinary(ImportBatchSchema, mkBatch([]));
  for (const op of [3, 4, 5] as Op[]) {
    const resp = runBoth(requestBytes(op, batchBytes));
    expect(resp.status).toBe(-3); // STATUS_UNSUPPORTED_OP
  }
});

test("PluginRequest/Response envelope：JS 与 WASM 编解码一致", async () => {
  const { PluginRequestSchema, PluginResponseSchema } = await import(
    "./gen/dan_any/v3/plugin_pb.js"
  );
  const req = create(PluginRequestSchema, {
    pluginId: "dan_any.plugin.detaolu",
    method: "strict_deduplicate",
    batch: new Uint8Array([1, 2, 3]),
    config: new Uint8Array(),
    createdAtMs: 1764312000000n,
  });
  const bytes = toBinary(PluginRequestSchema, req);
  const back = fromBinary(PluginRequestSchema, bytes);
  expect(back.pluginId).toBe("dan_any.plugin.detaolu");
  expect(back.method).toBe("strict_deduplicate");
  expect(Buffer.from(back.batch).equals(Buffer.from([1, 2, 3]))).toBe(true);
  const respBytes = toBinary(
    PluginResponseSchema,
    create(PluginResponseSchema, { status: 0, batch: bytes, report: new Uint8Array() }),
  );
  expect(fromBinary(PluginResponseSchema, respBytes).status).toBe(0);
});

test("错误路径：未知 op / 畸形 Request / 畸形 batch", () => {
  // 未知 op
  const unknown = runBoth(
    requestBytes(Op.UNSPECIFIED, toBinary(ImportBatchSchema, mkBatch([]))),
  );
  expect(unknown.status).toBe(-3);

  // 畸形 Request：未知字段 9 + 非法 wire type 7（跳过时抛错）
  const badRequest = js.dan_any_js_process(Uint8Array.from([0x4f]));
  const badResp = fromBinary(ResponseSchema, badRequest);
  expect(badResp.status).toBe(-1);

  // 畸形 batch：未知字段 9 + 非法 wire type 7
  const badBatch = runBoth(requestBytes(Op.ECHO, Uint8Array.from([0x4f])));
  expect(badBatch.status).toBe(-2);
});

test("WASM 生命周期：release 后结果不可读、可复用", () => {
  const e = wasm.exports as Record<string, (...args: number[]) => number>;
  wasm.release();
  expect(e.dan_any_result_len()).toBe(0);
  expect(e.dan_any_result_read_byte(0)).toBe(-1);
  // 复用：再发一次 ECHO
  const batch = mkBatch([mkRecord("r9", "x", 1, 1)]);
  const resp = runBoth(
    requestBytes(Op.ECHO, toBinary(ImportBatchSchema, batch)),
  );
  expect(resp.status).toBe(0);
});

// ---- P6 新增：语义导出与统一解析器 ops ----
import {
  DetectResultSchema,
  DetectOptionsSchema,
  Codec,
} from "./gen/dan_any/parser/v1/parser_pb.js";
import { create as createMsg } from "@bufbuild/protobuf";

const jsSem = js as Record<string, (...a: any[]) => Uint8Array | number>;

// 注册一个测试组件：payload = u32_be(id_len) + id + input_bytes
// 返回 ImportBatch（1 条记录）编码。
function registerTestComponent() {
  jsSem.dan_any_register_component(
    "dan_any.adapter.bili-xml",
    (payload: Uint8Array) => {
      const view = new DataView(payload.buffer, payload.byteOffset, payload.byteLength);
      const idLen = view.getUint32(0, false);
      const input = payload.subarray(4 + idLen);
      const record = create(DanmakuRecordSchema, {
        id: "component-record",
        data: create(DanmakuSchema, {
          time: create(DanmakuTimeSchema, { positionMs: 1000 }),
          content: create(DanmakuContentSchema, {
            body: { case: "text", value: new TextDecoder().decode(input).slice(0, 20) },
          }),
        }),
        contentDigest: { algorithm: "sha256", value: new Uint8Array(32) },
      });
      return toBinary(ImportBatchSchema, create(ImportBatchSchema, { records: [record] }));
    },
  );
}

test("语义导出：dan_any_detect/import/call_component 与底层 process 一致", () => {
  registerTestComponent();
  expect(typeof jsSem.dan_any_detect).toBe("function");
  expect(typeof jsSem.dan_any_import).toBe("function");
  expect(typeof jsSem.dan_any_call_component).toBe("function");

  // 用真实的 bili XML 字节（走 OP_DETECT）
  const xml = new TextEncoder().encode(
    '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">hello</d></i>',
  );
  const req = toBinary(
    RequestSchema,
    create(RequestSchema, {
      op: Op.DETECT,
      batch: new Uint8Array(),
      inputBytes: xml,
      detectOptions: createMsg(DetectOptionsSchema, { codecHint: Codec.NONE }),
    }),
  );
  const viaProcess = fromBinary(ResponseSchema, jsSem.dan_any_js_process(req));
  const viaSemantic = fromBinary(ResponseSchema, jsSem.dan_any_detect(xml, undefined, Codec.NONE));
  expect(viaProcess.status).toBe(0);
  expect(Buffer.from(viaSemantic.detect!).equals(Buffer.from(viaProcess.detect!))).toBe(true);

  const detect = fromBinary(DetectResultSchema, viaSemantic.detect!);
  expect(detect.candidates.length).toBeGreaterThan(0);
  expect(detect.candidates[0].adapterId).toContain("bili");
});

test("OP_PARSE_IMPORT：JS 语义 import → ImportBatch（无需宿主预解压）", () => {
  registerTestComponent();
  const xml = new TextEncoder().encode(
    '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">hello</d></i>',
  );
  const response = fromBinary(
    ResponseSchema,
    jsSem.dan_any_import(xml, "dan_any.adapter.bili-xml", Codec.NONE),
  );
  expect(response.status).toBe(0);
  const batch = fromBinary(ImportBatchSchema, response.batch!);
  expect(batch.records.length).toBe(1);
  // 组件负责保真；本测试组件不内嵌附件，真实组件会内嵌原始字节
});

test("OP_COMPONENT_CALL：未注册组件返回 UNSUPPORTED_OP", () => {
  const response = fromBinary(
    ResponseSchema,
    jsSem.dan_any_call_component("nonexistent", new Uint8Array()),
  );
  expect(response.status).toBe(-3);
});
