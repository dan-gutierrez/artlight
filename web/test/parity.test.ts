import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  interp,
  percentile,
  render,
  resolveLook,
  room,
  srgb,
  type Pixels,
} from "../src/index";

interface FixtureCase {
  name: string;
  picture: string;
  poster?: string;
  page: string;
  size: [number, number];
  rect: [number, number, number, number];
  params: {
    cap: number;
    reach: number;
    floor: number;
    sat: number;
    r: number;
    p: number;
    grid: number;
    dock?: [number, number, number];
  };
  grid: [number, number];
  isNeutral: boolean;
  bytesRange: [number, number];
  points: [number, number, number, number, number][];
}

interface RenderedCase {
  name: string;
  picture: string;
  page: string;
  width: number;
  height: number;
  grid: [number, number];
  points: [number, number, number, number, number, number][];
}

interface Fixture {
  tolerance: number;
  pictures: Record<string, string>;
  cases: FixtureCase[];
  rendered: RenderedCase[];
}

const fixturePath = fileURLToPath(new URL("../../fixtures/light-room.json", import.meta.url));
const fixture: Fixture = JSON.parse(readFileSync(fixturePath, "utf8"));

function decode(b64: string): Pixels {
  const binary = atob(b64);
  const width = 32;
  const height = 18;
  expect(binary.length).toBe(width * height * 3);
  const red = new Float64Array(width * height);
  const green = new Float64Array(width * height);
  const blue = new Float64Array(width * height);
  for (let i = 0; i < width * height; i++) {
    red[i] = binary.charCodeAt(i * 3) / 255;
    green[i] = binary.charCodeAt(i * 3 + 1) / 255;
    blue[i] = binary.charCodeAt(i * 3 + 2) / 255;
  }
  return { width, height, red, green, blue };
}

const writerLooks: Record<string, ReturnType<typeof resolveLook>> = {
  tv: resolveLook({
    page: { width: 1920, height: 1080 },
    rect: { x: 560, y: 0, width: 1360, height: 765 },
    dock: { from: 520, to: 680, level: 0.66 },
  }),
  phoneMusic: resolveLook({
    page: { width: 402, height: 874 },
    rect: { x: 20, y: 126, width: 362, height: 362 },
    cap: 0.125, reach: 0.60, floor: 0.20, sat: 0.44, r: 0.06, p: 2.0,
  }),
  mood: resolveLook({
    page: { width: 176, height: 90 },
    rect: { x: 108, y: 14, width: 56, height: 56 },
    cap: 0.115, reach: 0.45, floor: 0.30, sat: 0.34, r: 0.14, p: 1.6, grid: 48,
  }),
};

describe("Swift and web agree on the light grid", () => {
  for (const c of fixture.cases) {
    it(`${c.name} is within ${fixture.tolerance} of 255 per channel`, () => {
      const look = resolveLook({
        page: { width: c.size[0], height: c.size[1] },
        rect: { x: c.rect[0], y: c.rect[1], width: c.rect[2], height: c.rect[3] },
        cap: c.params.cap,
        reach: c.params.reach,
        floor: c.params.floor,
        sat: c.params.sat,
        r: c.params.r,
        p: c.params.p,
        grid: c.params.grid,
        dock: c.params.dock ? { from: c.params.dock[0], to: c.params.dock[1], level: c.params.dock[2] } : null,
      });
      const picture = decode(fixture.pictures[c.picture]);
      const poster = c.poster ? decode(fixture.pictures[c.poster]) : null;
      const map = room(picture, look, poster);
      expect(map).not.toBeNull();
      if (!map) return;
      expect([map.width, map.height]).toEqual(c.grid);
      expect(map.isNeutral).toBe(c.isNeutral);
      expect(map.bytes.length).toBe(map.width * map.height * 3);
      let worst = 0;
      for (const [x, y, r, g, b] of c.points) {
        const i = (y * map.width + x) * 3;
        const mine = [map.linear[i], map.linear[i + 1], map.linear[i + 2]].map((v) => srgb(v) * 255);
        const theirs = [r, g, b];
        for (let ch = 0; ch < 3; ch++) worst = Math.max(worst, Math.abs(mine[ch] - theirs[ch]));
      }
      expect(worst).toBeLessThanOrEqual(fixture.tolerance);
    });
  }
});

describe("Swift and web agree on the rendered, dithered light", () => {
  for (const c of fixture.rendered) {
    it(`${c.name} renders like Swift`, () => {
      const look = writerLooks[c.page];
      expect(look).toBeDefined();
      const map = room(decode(fixture.pictures[c.picture]), look);
      expect(map).not.toBeNull();
      if (!map) return;
      expect([map.width, map.height]).toEqual(c.grid);
      const rgba = render(map, c.width, c.height);
      expect(rgba.length).toBe(c.width * c.height * 4);
      let worst = 0;
      for (const [x, y, r, g, b, a] of c.points) {
        const i = (y * c.width + x) * 4;
        worst = Math.max(
          worst,
          Math.abs(rgba[i] - r), Math.abs(rgba[i + 1] - g), Math.abs(rgba[i + 2] - b), Math.abs(rgba[i + 3] - a),
        );
      }
      expect(worst).toBeLessThanOrEqual(fixture.tolerance);
    });
  }
});

describe("small helpers", () => {
  it("interp holds at both ends", () => {
    expect(interp(-10, [0, 1], [5, 10])).toBe(5);
    expect(interp(0.5, [0, 1], [5, 10])).toBe(7.5);
    expect(interp(10, [0, 1], [5, 10])).toBe(10);
  });
  it("percentile interpolates linearly", () => {
    expect(percentile([1, 2, 3, 4], 50)).toBeCloseTo(2.5, 12);
    expect(percentile([4, 1, 3, 2], 0)).toBe(1);
    expect(percentile([4, 1, 3, 2], 100)).toBe(4);
  });
  it("srgb maps 0 and 1 to 0 and 1", () => {
    expect(srgb(0)).toBe(0);
    expect(srgb(1)).toBeCloseTo(1, 12);
    expect(srgb(-1)).toBe(0);
    expect(srgb(2)).toBeCloseTo(1, 12);
  });
});
