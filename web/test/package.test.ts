import { existsSync, readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

const webDir = fileURLToPath(new URL("..", import.meta.url));
const pkg = JSON.parse(readFileSync(resolve(webDir, "package.json"), "utf8"));
const distIndex = resolve(webDir, "dist/index.js");

// These checks run against a build. Without one they are skipped, so `npm test`
// still works on a fresh checkout before `npm run build`.
describe.skipIf(!existsSync(distIndex))("package.json paths exist in the build", () => {
  const paths: string[] = [];

  for (const field of ["main", "module", "types"]) {
    if (typeof pkg[field] === "string") paths.push(pkg[field]);
  }
  const collect = (value: unknown): void => {
    if (typeof value === "string") paths.push(value);
    else if (value && typeof value === "object") Object.values(value).forEach(collect);
  };
  collect(pkg.exports);
  for (const entry of pkg.files ?? []) paths.push(entry);

  it("every path in package.json exists", () => {
    expect(paths.length).toBeGreaterThan(0);
    const missing = paths.filter((p) => !existsSync(resolve(webDir, p)));
    expect(missing).toEqual([]);
  });

  it("the built library is JavaScript with the documented exports", async () => {
    expect(pkg.main).toBe("./dist/index.js");
    expect(pkg.module).toBe("./dist/index.js");
    expect(pkg.types).toBe("./dist/index.d.ts");
    const mod = await import(distIndex);
    for (const name of ["lightFromImage", "paint", "toCSS", "render", "room", "resolveLook"]) {
      expect(typeof mod[name]).toBe("function");
    }
    expect(dirname(distIndex)).toBe(resolve(webDir, "dist"));
  });
});
