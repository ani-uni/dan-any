// convert：import + export 两阶段；slug / 全 id / 旧 transformer id 都能作为 to。
import { test, expect } from "vite-plus/test";

const jsPkg = await import("../bindings/js/dist/index.js");
const bili = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const ddplay = await import("../bindings/js/dist/exports/adapters/ddplay/json/index.js");

const xml = '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">convert test</d></i>';

function clientWithBili() {
  const client = jsPkg.createClient();
  client.use([bili.component, ddplay.component]);
  return client;
}

test("convert：to 接受 slug / 全 adapter id / 旧 transformer id", async () => {
  const targets = ["ddplay-json", "dan_any.adapter.ddplay-json", "dan_any.transformer.ddplay-json"];
  for (const to of targets) {
    const client = clientWithBili();
    const result = await client.convert(xml, { from: "bili-xml", to });
    expect(result.bundle.records.length).toBe(1);
    expect(result.bytes.length).toBeGreaterThan(0);
    expect(result.inputAdapterId).toBe("dan_any.adapter.bili-xml");
    expect(result.outputAdapterId).toBe("dan_any.adapter.ddplay-json");
  }
});

test("convert：目标导出组件未注册时抛结构化 DanAnyError（AbiStatus.UNSUPPORTED_OP）", async () => {
  const client = jsPkg.createClient();
  client.use(bili.component);
  await expect(client.convert(xml, { from: "bili-xml", to: "unknown-format" })).rejects.toMatchObject({
    name: "DanAnyError",
    code: 5,
  });
});
