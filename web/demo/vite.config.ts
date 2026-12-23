import { defineConfig } from "vite";
import { fileURLToPath } from "node:url";

const demoDir = fileURLToPath(new URL(".", import.meta.url));
const webDir = fileURLToPath(new URL("..", import.meta.url));

export default defineConfig({
  root: demoDir,
  base: "./",
  publicDir: fileURLToPath(new URL("./public", import.meta.url)),
  build: {
    outDir: fileURLToPath(new URL("../dist-demo", import.meta.url)),
    emptyOutDir: true,
  },
  resolve: {
    alias: {
      artlight: fileURLToPath(new URL("../src/index.ts", import.meta.url)),
    },
  },
  server: {
    fs: { allow: [webDir] },
  },
});
