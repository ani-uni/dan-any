// 每日弹幕热力端到端：宿主 env → JS/WASM 包装层注入 → 插件 method 输出密集 days[]。
import { test, expect } from "vite-plus/test";

const jsPkg = await import("../bindings/js/dist/index.js");
const biliSub = await import("../bindings/js/dist/exports/adapters/bili/xml/index.js");
const { allPluginComponents } = await import("../bindings/js/dist/exports/plugins/all/index.js");
const { DailyHeatmapConfigSchema, DailyHeatmapReportSchema, HeatmapConfigSchema, HeatmapReportSchema } = await import(
  "../bindings/js/dist/gen/dan_any/v3/analytics_pb.js"
);

const A = "dan_any.adapter.bili-xml";
const xml = '<i><chatid>42</chatid><d p="9.021,1,25,16777215,1516810212,0,f5b70f3d,4210753616,10">daily test</d></i>';

function makeClient() {
  const client = jsPkg.createClient({
    autoEnv: false,
    env: [
      { key: "TZ", value: "UTC+08:00" },
      { key: "TZ_OFFSET_SECONDS", value: "28800" },
    ],
  });
  for (const [id, component] of Object.entries(allPluginComponents)) {
    client.registerPluginModule(id, component as any);
  }
  return client;
}

test("daily_heatmap：注入时区后输出密集 days[]，setEnv 覆盖生效", async () => {
  const client = makeClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const batch = await client.import(xml, A, { adapters: [reg], codecHint: "none" });
  const batchBytes = jsPkg.toBinary(jsPkg.v3.DanmakuBundleSchema, batch);

  const configBytes = (start: string, end: string) => jsPkg.toBinary(
    DailyHeatmapConfigSchema,
    jsPkg.create(DailyHeatmapConfigSchema, { startDate: start, endDate: end }),
  );

  const resp = client.plugin(
    "dan_any.plugin.analytics", "daily_heatmap", configBytes("2018-01-25", "2018-01-27"), batchBytes,
  );
  expect(resp.status).toBe(0);
  const report = jsPkg.fromBinary(DailyHeatmapReportSchema, resp.report);
  expect(report.timezoneId).toBe("UTC+08:00");
  expect(report.days.length).toBe(3);
  expect(report.days[0].count).toBe(1);
  expect(report.days[1].count).toBe(0);
  expect(report.inputCount).toBe(1);

  client.setEnv([{ key: "TZ", value: "UTC" }, { key: "TZ_OFFSET_SECONDS", value: "0" }]);
  const resp2 = client.plugin(
    "dan_any.plugin.analytics", "daily_heatmap", configBytes("2018-01-25", "2018-01-27"), batchBytes,
  );
  const report2 = jsPkg.fromBinary(DailyHeatmapReportSchema, resp2.report);
  expect(report2.timezoneId).toBe("UTC");
});

test("heatmap：granularityMs=0 按 position 范围自动选粒度", async () => {
  const client = makeClient();
  const reg = client.registerComponentModule(A, biliSub.component);
  const batch = await client.import(xml, A, { adapters: [reg], codecHint: "none" });
  const batchBytes = jsPkg.toBinary(jsPkg.v3.DanmakuBundleSchema, batch);
  const configBytes = jsPkg.toBinary(
    HeatmapConfigSchema,
    jsPkg.create(HeatmapConfigSchema, { granularityMs: 0 }),
  );
  const resp = client.plugin("dan_any.plugin.analytics", "heatmap", configBytes, batchBytes);
  expect(resp.status).toBe(0);
  const report = jsPkg.fromBinary(HeatmapReportSchema, resp.report);
  // position=9021ms，默认 target_buckets=400 → ceil(9021/400)=23ms。
  expect(report.granularityMs).toBe(23);
  expect(report.videoDurationMs).toBe(9021);
  expect(report.points.length).toBe(393);
});
