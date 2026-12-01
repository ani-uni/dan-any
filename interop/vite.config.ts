import { defineConfig } from "vite-plus";

export default defineConfig({
  test: {
    environment: "node",
    include: ["*.test.ts"],
  },
  lint: { options: { typeAware: true, typeCheck: true } },
  fmt: {},
});
