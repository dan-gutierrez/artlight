import { defineConfig } from "vite";
import { fileURLToPath } from "node:url";

// Builds the library itself (dist/index.js next to the types from tsc).
export default defineConfig({
  build: {
    outDir: "dist",
    emptyOutDir: false,
    lib: {
      entry: fileURLToPath(new URL("src/index.ts", import.meta.url)),
      formats: ["es"],
      fileName: () => "index.js",
    },
  },
});
