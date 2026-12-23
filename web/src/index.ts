/**
 * ArtLight: lights a page from a picture.
 *
 * `lightFromImage` reads a picture and returns the light it throws on a page:
 * a small grid of colours, one cell per part of the page. `paint` draws that
 * grid on a canvas (blurred, resampled and dithered), and `toCSS` turns it
 * into a CSS gradient for a simple fallback.
 */

/** The light of a page: a grid of colours, row by row from the top left. */
export interface ArtLightMap {
  /** Cells across. */
  width: number;
  /** Cells down. */
  height: number;
  /** sRGB, 3 bytes per cell (red, green, blue). */
  bytes: Uint8Array;
  /** Linear light, 3 floats per cell, before byte rounding. */
  linear: Float32Array;
  /** The page the cells light, in CSS pixels. */
  page: { width: number; height: number };
  /** True when the picture has no colour worth taking: ink light, not a tint. */
  isNeutral: boolean;
}

/** A rectangle in page pixels. */
export interface Rect {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** Dimming below the stage: from y, to y, and the light that is left. */
export interface Dock {
  from: number;
  to: number;
  level?: number;
}

/** The numbers of a lit page. Everything but `page` and `rect` has a default. */
export interface Look {
  /** The page size, in CSS pixels. */
  page: { width: number; height: number };
  /** Where the picture hangs on the page, in CSS pixels. */
  rect: Rect;
  /** Luminance of the brightest cell. */
  cap?: number;
  /** How far the light reaches past the picture, as a part of the long side. */
  reach?: number;
  /** The light that is left far from the picture. */
  floor?: number;
  /** The strongest chroma over lightness the page takes. */
  sat?: number;
  /** The lamp's softness, as a part of the long side. */
  r?: number;
  /** The lamp's fall-off power. */
  p?: number;
  /** Less light below the stage. */
  dock?: Dock | null;
  /** Cells on the long side. */
  grid?: number;
}

/** An image that can be read: an image element, a canvas, or a bitmap. */
export type ImageSource = HTMLImageElement | HTMLCanvasElement | OffscreenCanvas | ImageBitmap;

export interface LightOptions extends Omit<Look, "page" | "rect"> {
  /** The page, in CSS pixels. */
  page: { width: number; height: number };
  /** Where the picture hangs on the page. Defaults to the top left at natural size. */
  rect?: Rect;
  /** A picture that lends its hues when the main picture is pale. */
  poster?: ImageSource;
  /** Longest side kept when reading the picture. Defaults to 640. */
  maxSide?: number;
}

/** Default values for the numbers of a lit page. */
export const defaults = {
  cap: 0.058,
  reach: 0.18,
  floor: 0.07,
  sat: 0.42,
  r: 0.10,
  p: 1.4,
  grid: 96,
  dockLevel: 0.66,
} as const;

/** Relative luminance under which ink at 80 percent still reads 4.5:1. */
export const dimTextLimit = 0.105;

/** A resolved look: every number filled in. */
export interface ResolvedLook {
  page: { width: number; height: number };
  rect: Rect;
  cap: number;
  reach: number;
  floor: number;
  sat: number;
  r: number;
  p: number;
  dock: { from: number; to: number; level: number } | null;
  grid: number;
}

// MARK: Colour

export interface RGB {
  red: number;
  green: number;
  blue: number;
}

/** sRGB to linear light. */
export function lin(c: number): number {
  return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

/** Linear light to sRGB, clamped to 0...1. */
export function srgb(c: number): number {
  const v = Math.min(Math.max(c, 0), 1);
  return v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055;
}

/** Relative luminance of linear light. */
export function luminance(r: number, g: number, b: number): number {
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

type Tuple3 = [number, number, number];

/** OKLab of linear sRGB. */
export function labLinear(rl: number, gl: number, bl: number): Tuple3 {
  const l = Math.cbrt(Math.max(0.4122214708 * rl + 0.5363325363 * gl + 0.0514459929 * bl, 0));
  const m = Math.cbrt(Math.max(0.2119034982 * rl + 0.6806995451 * gl + 0.1073969566 * bl, 0));
  const s = Math.cbrt(Math.max(0.0883024619 * rl + 0.2817188376 * gl + 0.6299787005 * bl, 0));
  return [
    0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s,
  ];
}

/** Linear sRGB of an OKLab colour (may fall outside 0...1). */
export function unlab(L: number, a: number, b: number): Tuple3 {
  const l_ = L + 0.3963377774 * a + 0.2158037573 * b;
  const m_ = L - 0.1055613458 * a - 0.0638541728 * b;
  const s_ = L - 0.0894841775 * a - 1.291485548 * b;
  const l = l_ * l_ * l_;
  const m = m_ * m_ * m_;
  const s = s_ * s_ * s_;
  return [
    4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s,
  ];
}

// MARK: Small helpers

function roundEven(x: number): number {
  const f = Math.floor(x);
  const d = x - f;
  if (d > 0.5) return f + 1;
  if (d < 0.5) return f;
  return f % 2 === 0 ? f : f + 1;
}

/** Piecewise linear interpolation, held at both ends. */
export function interp(x: number, xs: number[], ys: number[]): number {
  if (x <= xs[0]) return ys[0];
  for (let i = 1; i < xs.length; i++) {
    if (x <= xs[i]) {
      const t = (x - xs[i - 1]) / (xs[i] - xs[i - 1]);
      return ys[i - 1] + t * (ys[i] - ys[i - 1]);
    }
  }
  return ys[ys.length - 1];
}

/** Linear-interpolated percentile of an array of numbers. */
export function percentile(v: ArrayLike<number>, q: number): number {
  const s = Array.from(v).sort((a, b) => a - b);
  const pos = (q / 100) * (s.length - 1);
  const lo = Math.floor(pos);
  const hi = Math.min(lo + 1, s.length - 1);
  return s[lo] + (s[hi] - s[lo]) * (pos - lo);
}

function ramp(x: number, a: number, b: number): number {
  return Math.min(Math.max((x - a) / (b - a), 0), 1);
}

/** 1 from hue b to c, falling to 0 at a and d. Degrees. */
function arc(hue: number, a: number, b: number, c: number, d: number): number {
  let h = hue % 360;
  if (h < 0) h += 360;
  return Math.max(interp(h, [a, b, c, d], [0, 1, 1, 0]), interp(h + 360, [a, b, c, d], [0, 1, 1, 0]));
}

// MARK: Picture statistics

/** A picture as three channels of 0...1 sRGB, row by row. */
export interface Pixels {
  width: number;
  height: number;
  red: Float64Array;
  green: Float64Array;
  blue: Float64Array;
}

export interface Stats {
  lin: [Float64Array, Float64Array, Float64Array];
  l: Float64Array;
  a: Float64Array;
  b: Float64Array;
  chroma: Float64Array;
}

function statsOf(lin: [Float64Array, Float64Array, Float64Array]): Stats {
  const n = lin[0].length;
  const L = new Float64Array(n);
  const A = new Float64Array(n);
  const B = new Float64Array(n);
  const chroma = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    const [l, a, b] = labLinear(lin[0][i], lin[1][i], lin[2][i]);
    L[i] = l;
    A[i] = a;
    B[i] = b;
    chroma[i] = Math.sqrt(a * a + b * b);
  }
  return { lin, l: L, a: A, b: B, chroma };
}

/** Resampling weights for one axis: first input cell and weights for each output cell. */
export function axisWeights(from: number, to: number, box: boolean): { start: number; w: Float64Array }[] {
  const scale = from / to;
  const fscale = Math.max(scale, 1);
  const support = (box ? 0.5 : 2.0) * fscale;
  const out: { start: number; w: Float64Array }[] = [];
  for (let x = 0; x < to; x++) {
    const center = (x + 0.5) * scale;
    const lo = Math.max(0, Math.trunc(center - support + 0.5));
    const hi = Math.min(from, Math.trunc(center + support + 0.5));
    const w: number[] = [];
    for (let i = lo; i < hi; i++) {
      const t = (i - center + 0.5) / fscale;
      if (box) {
        w.push(t > -0.5 && t <= 0.5 ? 1 : 0);
      } else {
        const a = -0.5;
        const v = Math.abs(t);
        w.push(v < 1 ? ((a + 2) * v - (a + 3)) * v * v + 1 : v < 2 ? (((v - 5) * v + 8) * v - 4) * a : 0);
      }
    }
    const sum = w.reduce((s, v) => s + v, 0);
    const weights = sum !== 0
      ? Float64Array.from(w, (v) => v / sum)
      : new Float64Array(w.length).fill(1 / Math.max(w.length, 1));
    out.push({ start: lo, w: weights });
  }
  return out;
}

/** A channel resized along both axes, rows then columns. */
export function resizeChannel(
  c: ArrayLike<number>, w: number, h: number, nw: number, nh: number, box: boolean, quantise: boolean,
): Float64Array {
  const cx = axisWeights(w, nw, box);
  const cy = axisWeights(h, nh, box);
  const tmp = new Float64Array(nw * h);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < nw; x++) {
      let acc = 0;
      const ax = cx[x];
      for (let k = 0; k < ax.w.length; k++) acc += ax.w[k] * c[y * w + ax.start + k];
      tmp[y * nw + x] = quantise ? Math.round(acc * 255) / 255 : acc;
    }
  }
  const out = new Float64Array(nw * nh);
  for (let y = 0; y < nh; y++) {
    const ay = cy[y];
    for (let x = 0; x < nw; x++) {
      let acc = 0;
      for (let k = 0; k < ay.w.length; k++) acc += ay.w[k] * tmp[(ay.start + k) * nw + x];
      out[y * nw + x] = quantise ? Math.round(acc * 255) / 255 : acc;
    }
  }
  return out;
}

function boxResize(p: Pixels, w: number, h: number): [Float64Array, Float64Array, Float64Array] {
  const one = (c: Float64Array): Float64Array =>
    p.width === w && p.height === h ? c.slice() : resizeChannel(c, p.width, p.height, w, h, true, true);
  return [one(p.red), one(p.green), one(p.blue)];
}

/** The picture reduced to w by h cells with a box filter, in linear light, with OKLab and chroma. */
export function stats(p: Pixels, w: number, h: number): Stats {
  const ch = boxResize(p, w, h);
  const lin = ch.map((c) => c.map(lin0)) as [Float64Array, Float64Array, Float64Array];
  return statsOf(lin);
}

function lin0(c: number): number {
  return lin(c);
}

/** How coloured a picture is: the chroma over lightness that a quarter of its light exceeds. */
export function strength(p: Pixels): number {
  const s = stats(p, 96, 54);
  const n = s.chroma.length;
  const q = new Float64Array(n);
  const w = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    q[i] = s.chroma[i] / Math.max(s.l[i], 1e-3);
    w[i] = Math.sqrt(luminance(s.lin[0][i], s.lin[1][i], s.lin[2][i]));
  }
  const order = Array.from({ length: n }, (_, i) => i).sort((i, j) => (q[i] < q[j] ? -1 : q[i] > q[j] ? 1 : i - j));
  let acc = 0;
  const cum: number[] = [];
  for (const i of order) {
    acc += w[i];
    cum.push(acc);
  }
  const target = 0.75 * acc;
  let at = cum.findIndex((v) => v >= target);
  if (at < 0) at = n - 1;
  return q[order[at]];
}

function hues(s: Stats): { hue: Float64Array; q: Float64Array } {
  const n = s.chroma.length;
  const hue = new Float64Array(n);
  const q = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    hue[i] = (Math.atan2(s.b[i], s.a[i]) * 180) / Math.PI;
    q[i] = s.chroma[i] / Math.max(s.l[i], 0.001);
  }
  return { hue, q };
}

/**
 * How much of its colour each part of the picture lights the page with (1 all,
 * 0 only its brightness), or null when nothing is left out.
 */
export function coolWeights(s: Stats): Float64Array | null {
  const { hue: h, q } = hues(s);
  const n = h.length;
  let cool = 0;
  let all = 0;
  for (let i = 0; i < n; i++) {
    const y = Math.sqrt(luminance(s.lin[0][i], s.lin[1][i], s.lin[2][i]));
    cool += y * arc(h[i], 150, 175, 300, 320) * ramp(q[i], 0.06, 0.1);
    all += y;
  }
  const kk = ramp(cool / Math.max(all, 1e-9), 0.11, 0.13);
  if (kk === 0) return null;
  const out = new Float64Array(n);
  for (let i = 0; i < n; i++) out[i] = 1 - kk * arc(h[i], 330, 350, 470, 490) * ramp(q[i], 0.03, 0.08);
  return out;
}

/** How much of a picture's colour is both violet and orange. Zero for a picture that is red, or pink, alone. */
export function seamWeight(s: Stats): number {
  const { hue: h, q } = hues(s);
  const n = h.length;
  let total = 0;
  let violet = 0;
  let orange = 0;
  for (let i = 0; i < n; i++) {
    const w = Math.sqrt(luminance(s.lin[0][i], s.lin[1][i], s.lin[2][i])) * (q[i] > 0.08 ? q[i] : 0);
    total += w;
    violet += w * arc(h[i], 205, 225, 338, 352);
    orange += w * arc(h[i], 24, 36, 100, 115);
  }
  const t = Math.max(total, 1e-9);
  return ramp(Math.min(violet / t, orange / t), 0.06, 0.12);
}

/** Where violet and orange add up to crimson, keep to the violet or the gold and cross quickly and pale. */
function seam(hue: number, chroma: number, m: number): [number, number] {
  let d = ((hue * 180) / Math.PI + 180) % 360;
  if (d < 0) d += 360;
  d -= 180;
  const inside = d > -75 && d < 60;
  let z = Math.min(Math.max(1 - Math.abs(d - 20) / 16, 0), 1);
  z = z * z * (3 - 2 * z);
  const out = inside ? d + m * (interp(d, [-75, -50, 10, 30, 60], [-75, -62, -50, 50, 60]) - d) : d;
  return [(out * Math.PI) / 180, chroma * (1 - 0.5 * m * z)];
}

const INK_HUE = 64.0;
const INK_CHROMA = 0.036;
const GOLD_WEIGHT = 0.9;

/** Largest chroma over lightness sRGB can show at a hue, at any luminance. Hues -90...270. */
const GAMUT: { hues: number[]; chroma: number[] } = (() => {
  const hues: number[] = [];
  const chroma: number[] = [];
  for (let h = -90; h <= 270; h++) {
    let lo = 0;
    let hi = 0.8;
    const r = (h * Math.PI) / 180;
    for (let i = 0; i < 30; i++) {
      const m = (lo + hi) / 2;
      const c = unlab(1, m * Math.cos(r), m * Math.sin(r));
      if (Math.min(c[0], c[1], c[2]) >= 0) lo = m;
      else hi = m;
    }
    hues.push(h);
    chroma.push(lo);
  }
  return { hues, chroma };
})();

/** Hue (degrees) and chroma over lightness of light at relative brightness t (0 dim, 1 bright). */
export function coal(hue: number, s: number, t: number, cap: number): [number, number] {
  let h = (hue + 90) % 360;
  if (h < 0) h += 360;
  h -= 90;
  const gold = interp(h, [45, 80], [52, 62]) + interp(cap, [0.058, 0.125], [0, 10]);
  h += (gold - h) * interp(h, [30, 38, 84, 100], [0, 1, 1, 0]) * GOLD_WEIGHT;
  h += interp(h, [92, 100, 118, 140], [0, 16, 16, 0]) * (1 - t);
  const red = interp(h, [-20, -2, 78, 92], [0, 1, 1, 0]);
  const lo = interp(h, [42, 60], [0.08, 0.45]);
  const f = lo + (1 - lo) * interp(t, [0.15, 0.75], [0, 1]);
  const pink = interp(h, [-62, -34, -2, 0], [0, 1, 1, 0]);
  const k = Math.max(red, pink);
  h += (INK_HUE - h) * red * Math.pow(1 - f, 1.2) * interp(h, [-8, 2], [0, 1]);
  const c = s * (1 - k * (1 - f));
  return [h, c + (Math.min(c, interp(h, GAMUT.hues, GAMUT.chroma)) - c) * red];
}

// MARK: The lamp sum

/**
 * Every cell of the page adds up the light of all parts of the picture:
 * weight (d^2 + soft^2)^-p, normalised, in linear light. `e` has three
 * channels, or six when a second sum is wanted from the same weights.
 */
export function lampSum(
  X: Float64Array, Y: Float64Array, sx: Float32Array, sy: Float32Array,
  e: ArrayLike<number>[], soft: number, p: number,
): Float64Array[] {
  const n = X.length;
  const ns = sx.length;
  const r2 = Math.fround(soft * soft);
  const nc = e.length;
  const out: Float64Array[] = [];
  for (let c = 0; c < nc; c++) out.push(new Float64Array(n));
  const q = new Float32Array(ns);
  const w = new Float32Array(ns);
  const squared = p === 2;
  const negP = Math.fround(-p);
  for (let i = 0; i < n; i++) {
    const cx = Math.fround(X[i]);
    const cy = Math.fround(Y[i]);
    for (let j = 0; j < ns; j++) {
      const dx = Math.fround(cx - sx[j]);
      const dy = Math.fround(cy - sy[j]);
      q[j] = Math.fround(Math.fround(Math.fround(dx * dx) + Math.fround(dy * dy)) + r2);
    }
    if (squared) {
      for (let j = 0; j < ns; j++) w[j] = Math.fround(1 / Math.fround(q[j] * q[j]));
    } else {
      for (let j = 0; j < ns; j++) {
        w[j] = Math.fround(Math.exp(Math.fround(negP * Math.fround(Math.log(q[j])))));
      }
    }
    let sum = 0;
    let a = 0;
    let b = 0;
    let c = 0;
    for (let j = 0; j < ns; j++) {
      const wj = w[j];
      sum += wj;
      a += wj * e[0][j];
      b += wj * e[1][j];
      c += wj * e[2][j];
    }
    out[0][i] = a / sum;
    out[1][i] = b / sum;
    out[2][i] = c / sum;
    if (nc === 6) {
      let a2 = 0;
      let b2 = 0;
      let c2 = 0;
      for (let j = 0; j < ns; j++) {
        const wj = w[j];
        a2 += wj * e[3][j];
        b2 += wj * e[4][j];
        c2 += wj * e[5][j];
      }
      out[3][i] = a2 / sum;
      out[4][i] = b2 / sum;
      out[5][i] = c2 / sum;
    }
  }
  return out;
}

// MARK: Room

function validPixels(p: Pixels | null | undefined): boolean {
  return !!p && p.width > 0 && p.height > 0
    && p.red.length === p.width * p.height && p.green.length === p.red.length && p.blue.length === p.red.length;
}

/**
 * The light of a picture on a page. A pale picture asks `poster` for hues.
 * Returns null when the picture or the look is unusable.
 */
export function room(p: Pixels, look: ResolvedLook, poster: Pixels | null = null): ArtLightMap | null {
  if (!validPixels(p) || (poster !== null && !validPixels(poster))) return null;
  const page = look.page;
  if (!(page.width > 0 && page.height > 0 && look.rect.width > 0 && look.rect.height > 0 && look.grid > 0)) return null;
  const long = Math.max(page.width, page.height);
  const u = long / look.grid;
  const gw = Math.max(1, roundEven(page.width / u));
  const gh = Math.max(1, roundEven(page.height / u));
  const aspect = p.width / p.height;
  const nw = aspect >= 1 ? 32 : roundEven(32 * aspect);
  const nh = aspect >= 1 ? Math.max(4, roundEven(32 / aspect)) : 32;
  let s = stats(p, nw, nh);
  let k0 = strength(p);
  if (poster !== null && k0 < 0.075 && strength(poster) > 0.09) {
    // A pale picture asks its poster: its hue, at the picture's lightness.
    const q = stats(poster, nw, nh);
    const a: [Float64Array, Float64Array, Float64Array] = [
      new Float64Array(nw * nh), new Float64Array(nw * nh), new Float64Array(nw * nh),
    ];
    for (let i = 0; i < nw * nh; i++) {
      const ch = Math.max(Math.sqrt(q.a[i] * q.a[i] + q.b[i] * q.b[i]), 1e-4);
      const k = (0.13 * s.l[i]) / ch;
      const [r, g, b] = unlab(s.l[i], q.a[i] * k * 0.8 + s.a[i] * 0.2, q.b[i] * k * 0.8 + s.b[i] * 0.2);
      a[0][i] = Math.max(r, 0);
      a[1][i] = Math.max(g, 0);
      a[2][i] = Math.max(b, 0);
    }
    s = statsOf(a);
    k0 = Math.min(strength(poster), 0.09);
  }
  const mono = k0 < 0.028;
  const full = interp(k0, [0.03, 0.1, 0.25], [0.06, 0.34, look.sat]);

  // The lamps: one per cell of the picture, where the page shows it.
  const x0 = look.rect.x;
  const y0 = look.rect.y;
  const rw = look.rect.width;
  const rh = look.rect.height;
  const ns = nw * nh;
  const sx = new Float32Array(ns);
  const sy = new Float32Array(ns);
  const e: [Float32Array, Float32Array, Float32Array] = [new Float32Array(ns), new Float32Array(ns), new Float32Array(ns)];
  for (let j = 0; j < ns; j++) {
    sx[j] = x0 + ((j % nw) + 0.5) / nw * rw;
    sy[j] = y0 + (Math.floor(j / nw) + 0.5) / nh * rh;
    const vivid = 1 + 7 * s.chroma[j]; // vivid parts count for more
    for (let c = 0; c < 3; c++) e[c][j] = s.lin[c][j] * vivid;
  }
  const n = gw * gh;
  const X = new Float64Array(n);
  const Y = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    X[i] = ((i % gw) + 0.5) * u;
    Y[i] = (Math.floor(i / gw) + 0.5) * u;
  }
  // The colour of the light: the same sum without what coolWeights leaves out.
  // Brightness (exposure, t, the luminance solve) keeps using m alone.
  const k = mono ? null : coolWeights(s);
  const e6: ArrayLike<number>[] = k
    ? [...e, ...[0, 1, 2].map((c) => Float32Array.from({ length: ns }, (_, j) => e[c][j] * k[j]))]
    : e;
  const both = lampSum(X, Y, sx, sy, e6, look.r * long, look.p);
  const m = both.slice(0, 3);
  const g = k === null ? m : both.slice(3, 6);

  // Exposure: this picture's own 85th percentile. Then fall-off as light does.
  const yv = new Float64Array(n);
  for (let i = 0; i < n; i++) yv[i] = luminance(m[0][i], m[1][i], m[2][i]) + 1e-6;
  const expo = percentile(yv, 85);
  const t = new Float64Array(n);
  for (let i = 0; i < n; i++) t[i] = 1 - Math.exp((-1.2 * yv[i]) / expo);
  let tmax = -Infinity;
  for (let i = 0; i < n; i++) tmax = Math.max(tmax, t[i]);
  for (let i = 0; i < n; i++) {
    const dx = Math.max(0, Math.max(x0 - X[i], X[i] - x0 - rw));
    const dy = Math.max(0, Math.max(y0 - Y[i], Y[i] - y0 - rh));
    const d = Math.sqrt(dx * dx + dy * dy) / long;
    t[i] = (t[i] / tmax) * (look.floor + (1 - look.floor) / Math.pow(1 + (d / look.reach) * (d / look.reach), 1.2));
    if (look.dock) {
      const q = Math.min(Math.max((Y[i] - look.dock.from) / (look.dock.to - look.dock.from), 0), 1);
      t[i] *= 1 - (1 - look.dock.level) * q * q * (3 - 2 * q);
    }
  }

  // Hue and chroma of the light.
  const labL = new Float64Array(n);
  const labA = new Float64Array(n);
  const labB = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    const [l, a, b] = labLinear(g[0][i], g[1][i], g[2][i]);
    labL[i] = l;
    labA[i] = a;
    labB[i] = b;
  }
  const s2 = new Float64Array(n);
  const hue = new Float64Array(n);
  for (let i = 0; i < n; i++) {
    s2[i] = Math.sqrt(labA[i] * labA[i] + labB[i] * labB[i]) / Math.max(labL[i], 1e-3);
    hue[i] = Math.atan2(labB[i], labA[i]);
  }
  if (mono) {
    for (let i = 0; i < n; i++) {
      hue[i] = (INK_HUE * Math.PI) / 180;
      s2[i] = INK_CHROMA;
    }
  } else {
    const seamed = seamWeight(s);
    if (seamed > 0) {
      for (let i = 0; i < n; i++) {
        const [h, c] = seam(hue[i], s2[i], seamed);
        hue[i] = h;
        s2[i] = c;
      }
    }
    const top = percentile(s2, 80);
    for (let i = 0; i < n; i++) {
      const [h, c] = coal((hue[i] * 180) / Math.PI, Math.min((s2[i] * full) / top, full * 1.15), t[i], look.cap);
      hue[i] = (h * Math.PI) / 180;
      s2[i] = c;
    }
  }

  // Solve OKLab lightness so the luminance is exactly cap x t.
  const out = new Float32Array(n * 3);
  for (let i = 0; i < n; i++) {
    const cosH = Math.cos(hue[i]);
    const sinH = Math.sin(hue[i]);
    const col = (l: number): Tuple3 => {
      const c = unlab(l, l * s2[i] * cosH, l * s2[i] * sinH);
      return [Math.max(c[0], 0), Math.max(c[1], 0), Math.max(c[2], 0)];
    };
    const target = look.cap * t[i];
    let l = Math.cbrt(target);
    for (let it = 0; it < 4; it++) {
      const c = col(l);
      l *= Math.cbrt(target / Math.max(luminance(c[0], c[1], c[2]), 1e-6));
    }
    const c = col(l);
    out[i * 3] = c[0];
    out[i * 3 + 1] = c[1];
    out[i * 3 + 2] = c[2];
  }
  return makeMap(gw, gh, out, page, mono);
}

function makeMap(
  width: number, height: number, linear: Float32Array,
  page: { width: number; height: number }, isNeutral: boolean,
): ArtLightMap {
  const bytes = new Uint8Array(linear.length);
  for (let i = 0; i < linear.length; i++) bytes[i] = Math.round(srgb(linear[i]) * 255);
  return { width, height, bytes, linear, page: { width: page.width, height: page.height }, isNeutral };
}

// MARK: Reading an image

/** The picture reduced so its longest side is at most `maxSide`, as 0...1 sRGB channels. Transparent pixels count as black. */
export function pixelsFromImage(image: ImageSource, maxSide = 640): Pixels | null {
  const w = image.width;
  const h = image.height;
  if (!(w > 0 && h > 0)) return null;
  const scale = Math.min(1, maxSide / Math.max(w, h));
  const tw = Math.max(1, Math.round(w * scale));
  const th = Math.max(1, Math.round(h * scale));
  const canvas: HTMLCanvasElement | OffscreenCanvas = typeof OffscreenCanvas !== "undefined"
    ? new OffscreenCanvas(tw, th)
    : Object.assign(document.createElement("canvas"), { width: tw, height: th });
  const ctx = canvas.getContext("2d") as CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D | null;
  if (!ctx) return null;
  ctx.imageSmoothingEnabled = true;
  ctx.imageSmoothingQuality = "high";
  ctx.drawImage(image as CanvasImageSource, 0, 0, tw, th);
  const data = ctx.getImageData(0, 0, tw, th).data;
  const out: Pixels = {
    width: tw, height: th,
    red: new Float64Array(tw * th), green: new Float64Array(tw * th), blue: new Float64Array(tw * th),
  };
  for (let i = 0; i < tw * th; i++) {
    // Drawn on a transparent canvas and blended over black: the colour as drawn, times alpha.
    out.red[i] = data[i * 4] / 255;
    out.green[i] = data[i * 4 + 1] / 255;
    out.blue[i] = data[i * 4 + 2] / 255;
  }
  return out;
}

/** Fill in every default of a look. */
export function resolveLook(look: Look): ResolvedLook {
  return {
    page: look.page,
    rect: look.rect,
    cap: look.cap ?? defaults.cap,
    reach: look.reach ?? defaults.reach,
    floor: look.floor ?? defaults.floor,
    sat: look.sat ?? defaults.sat,
    r: look.r ?? defaults.r,
    p: look.p ?? defaults.p,
    grid: look.grid ?? defaults.grid,
    dock: look.dock
      ? { from: look.dock.from, to: look.dock.to, level: look.dock.level ?? defaults.dockLevel }
      : null,
  };
}

/**
 * The light a picture throws on a page.
 *
 * `opts.page` is the page size in CSS pixels; `opts.rect` is where the picture
 * hangs on it. Returns null when the picture has no pixels or the look is
 * unusable (zero size or grid).
 */
export function lightFromImage(img: ImageSource, opts: LightOptions): ArtLightMap | null {
  const p = pixelsFromImage(img, opts.maxSide ?? 640);
  if (!p) return null;
  const rect = opts.rect ?? { x: 0, y: 0, width: img.width, height: img.height };
  const resolved = resolveLook({ ...opts, rect });
  let poster: Pixels | null = null;
  if (opts.poster) {
    poster = pixelsFromImage(opts.poster, opts.maxSide ?? 640);
    if (!poster) return null;
  }
  return room(p, resolved, poster);
}

/** Relative luminance of a cell, from the solved linear light. */
export function cellLuminance(light: ArtLightMap, x: number, y: number): number {
  const i = (y * light.width + x) * 3;
  return luminance(light.linear[i], light.linear[i + 1], light.linear[i + 2]);
}

/**
 * Whether dim ink (ink at 80 percent) reads 4.5:1 over every cell that
 * touches `rect` (in page pixels): all are under `dimTextLimit`.
 */
export function allowsDimText(light: ArtLightMap, rect: Rect): boolean {
  const { page, width, height } = light;
  if (!(page.width > 0 && page.height > 0 && width > 0 && height > 0)) return false;
  const cw = page.width / width;
  const ch = page.height / height;
  const x0 = Math.max(0, Math.floor(rect.x / cw));
  const x1 = Math.min(width - 1, Math.ceil((rect.x + rect.width) / cw) - 1);
  const y0 = Math.max(0, Math.floor(rect.y / ch));
  const y1 = Math.min(height - 1, Math.ceil((rect.y + rect.height) / ch) - 1);
  if (x0 > x1 || y0 > y1) return true;
  for (let y = y0; y <= y1; y++) {
    for (let x = x0; x <= x1; x++) {
      if (cellLuminance(light, x, y) > dimTextLimit) return false;
    }
  }
  return true;
}

/** The cell at a position as an sRGB colour, 0...1. */
export function cellRGB(light: ArtLightMap, x: number, y: number): RGB {
  const i = (y * light.width + x) * 3;
  return { red: light.bytes[i] / 255, green: light.bytes[i + 1] / 255, blue: light.bytes[i + 2] / 255 };
}

// MARK: Rendering

function softBlur(a: Float32Array, w: number, h: number, r: number): Float32Array {
  const n = Math.max(1, Math.trunc(r * 3));
  let k = new Float64Array(2 * n + 1);
  for (let i = -n; i <= n; i++) k[i + n] = Math.exp(-0.5 * Math.pow(i / r, 2));
  const sum = k.reduce((s, v) => s + v, 0);
  k = k.map((v) => v / sum);
  const tmp = new Float32Array(a.length);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      let acc = 0;
      for (let t = -n; t <= n; t++) acc += k[t + n] * a[y * w + Math.min(Math.max(x + t, 0), w - 1)];
      tmp[y * w + x] = acc;
    }
  }
  const out = new Float32Array(a.length);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      let acc = 0;
      for (let t = -n; t <= n; t++) acc += k[t + n] * tmp[Math.min(Math.max(y + t, 0), h - 1) * w + x];
      out[y * w + x] = acc;
    }
  }
  return out;
}

const MASK64 = BigInt("0xFFFFFFFFFFFFFFFF");
const DITHER_MUL = BigInt("0x2545F4914F6CDD1D");

/**
 * The grid blurred by its long side / 70, grown to `width` by `height` with a
 * bicubic filter, with a seeded triangular dither of plus or minus 1.1/255 so
 * large flat areas show no bands. sRGB bytes, four per pixel, alpha 255.
 */
export function render(light: ArtLightMap, width: number, height: number): Uint8ClampedArray {
  const gridW = light.width;
  const gridH = light.height;
  const n = gridW * gridH;
  const sigma = Math.max(gridW, gridH) / 70;
  const chans: Float64Array[] = [];
  for (let c = 0; c < 3; c++) {
    const flat = new Float32Array(n);
    for (let i = 0; i < n; i++) flat[i] = light.linear[i * 3 + c];
    const blurred = softBlur(flat, gridW, gridH, sigma);
    chans.push(resizeChannel(blurred, gridW, gridH, width, height, false, false));
  }
  let rng = BigInt("0x9E3779B97F4A7C15");
  const unit = (): number => {
    rng = (rng ^ (rng >> BigInt(12))) & MASK64;
    rng = (rng ^ ((rng << BigInt(25)) & MASK64)) & MASK64;
    rng = (rng ^ (rng >> BigInt(27))) & MASK64;
    return Number(((rng * DITHER_MUL) & MASK64) >> BigInt(11)) / 9007199254740992;
  };
  const out = new Uint8ClampedArray(width * height * 4);
  for (let p = 0; p < width * height; p++) {
    for (let c = 0; c < 3; c++) {
      const v = srgb(chans[c][p]) * 255 + 1.1 * (unit() + unit() - 1);
      out[p * 4 + c] = Math.min(Math.max(Math.round(v), 0), 255);
    }
    out[p * 4 + 3] = 255;
  }
  return out;
}

/**
 * The light as a canvas of `width` by `height` pixels, blurred and dithered.
 * Defaults to four pixels per cell. Useful for crossfading one picture's
 * light into another: draw each canvas over the previous one.
 */
export function produce(light: ArtLightMap, width?: number, height?: number): HTMLCanvasElement {
  const w = width ?? light.width * 4;
  const h = height ?? light.height * 4;
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext("2d");
  if (ctx) {
    const rgba = render(light, w, h);
    const image = ctx.createImageData(w, h);
    image.data.set(rgba);
    ctx.putImageData(image, 0, 0);
  }
  return canvas;
}

/**
 * Paint the light on a canvas, blurred and dithered. The canvas is resized to
 * `width` by `height` if given, else four pixels per cell.
 */
export function paint(
  canvas: HTMLCanvasElement | OffscreenCanvas, light: ArtLightMap, width?: number, height?: number,
): void {
  const w = width ?? light.width * 4;
  const h = height ?? light.height * 4;
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext("2d") as CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D | null;
  if (!ctx) return;
  const rgba = render(light, w, h);
  const image = ctx.createImageData(w, h);
  image.data.set(rgba);
  ctx.putImageData(image, 0, 0);
}

/**
 * The light as a CSS background: one vertical band per row of cells, each a
 * horizontal linear gradient. A simple fallback without the blur.
 */
export function toCSS(light: ArtLightMap): string {
  const { width, height, bytes } = light;
  const rows: string[] = [];
  const step = 100 / height;
  for (let y = 0; y < height; y++) {
    const stops: string[] = [];
    for (let x = 0; x < width; x++) {
      const i = (y * width + x) * 3;
      const pct = width > 1 ? (x / (width - 1)) * 100 : 0;
      stops.push(`rgb(${bytes[i]},${bytes[i + 1]},${bytes[i + 2]}) ${pct.toFixed(2)}%`);
    }
    const top = (y * step).toFixed(2);
    const bottom = ((y + 1) * step).toFixed(2);
    rows.push(`linear-gradient(90deg, ${stops.join(", ")}) ${top}% ${bottom}%`);
  }
  return rows.join(", ");
}
