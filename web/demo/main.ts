import {
  cellRGB,
  lin,
  lightFromImage,
  luminance,
  paint,
  type ArtLightMap,
  type Rect,
} from "../src/index";
import { posters } from "./posters";

const lightBox = document.getElementById("light") as HTMLDivElement;
const picture = document.getElementById("picture") as HTMLCanvasElement;
const dropping = document.getElementById("dropping") as HTMLDivElement;
const frame = picture.parentElement as HTMLDivElement;
const nameEl = document.getElementById("picture-name") as HTMLSpanElement;
const pickBtn = document.getElementById("pick") as HTMLButtonElement;
const fileInput = document.getElementById("file") as HTMLInputElement;
const position = document.getElementById("position") as HTMLInputElement;
const positionOut = document.getElementById("position-out") as HTMLOutputElement;
const strip = document.getElementById("strip") as HTMLDivElement;
const copyBtn = document.getElementById("copy") as HTMLButtonElement;
const copyState = document.getElementById("copy-state") as HTMLSpanElement;
const codeSample = document.getElementById("code-sample") as HTMLElement;
const lightTextBtn = document.getElementById("light-text") as HTMLButtonElement;
const darkTextBtn = document.getElementById("dark-text") as HTMLButtonElement;
const textHint = document.getElementById("text-hint") as HTMLParagraphElement;

const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");

const TEXT_LIGHT = { name: "Light text", rgb: [1, 245 / 255, 231 / 255], css: "#fff5e7", scrim: "8, 6, 12" };
const TEXT_DARK = { name: "Dark text", rgb: [0x24 / 255, 0x1a / 255, 0x12 / 255], css: "#241a12", scrim: "255, 248, 236" };
type TextChoice = typeof TEXT_LIGHT | typeof TEXT_DARK;

let currentPoster = 0;
let currentText: TextChoice = TEXT_LIGHT;
let currentPicture: HTMLCanvasElement = picture;
let pictureName = "Ember Dusk";
let lastLight: ArtLightMap | null = null;
let scrimAlpha = 0;
let updateQueued = false;

// Two stacked canvases so a new light can crossfade over the old one.
const layers = [document.createElement("canvas"), document.createElement("canvas")];
layers.forEach((c, i) => {
  c.className = "layer";
  c.style.cssText = "position:absolute;inset:0;width:100%;height:100%;opacity:0;transition:opacity 0.7s cubic-bezier(0.22,0.61,0.36,1)";
  c.setAttribute("aria-hidden", "true");
  if (i === 0) { c.style.opacity = "1"; c.dataset.front = "1"; }
  lightBox.appendChild(c);
});
const scrim = document.createElement("div");
scrim.className = "scrim";
scrim.style.cssText = "position:absolute;inset:0;pointer-events:none;transition:opacity 0.6s cubic-bezier(0.22,0.61,0.36,1)";
scrim.setAttribute("aria-hidden", "true");
lightBox.appendChild(scrim);

function visibilityRatio(a: number, b: number): number {
  const hi = Math.max(a, b);
  const lo = Math.min(a, b);
  return (hi + 0.05) / (lo + 0.05);
}

/** Worst contrast against the text colour for every cell after a scrim of `alpha`. */
function worstContrast(light: ArtLightMap, text: TextChoice, alpha: number): number {
  const srgbScrim = text.scrim.split(",").map((v) => Number(v.trim()) / 255);
  const textLum = luminance(lin(text.rgb[0]), lin(text.rgb[1]), lin(text.rgb[2]));
  let worst = 99;
  for (let y = 0; y < light.height; y++) {
    for (let x = 0; x < light.width; x++) {
      const c = cellRGB(light, x, y);
      const r = c.red * (1 - alpha) + srgbScrim[0] * alpha;
      const g = c.green * (1 - alpha) + srgbScrim[1] * alpha;
      const b = c.blue * (1 - alpha) + srgbScrim[2] * alpha;
      const cell = luminance(lin(r), lin(g), lin(b));
      worst = Math.min(worst, visibilityRatio(cell, textLum));
    }
  }
  return worst;
}

/** The least scrim, in sRGB steps, that brings every cell to 4.5:1 against the text. */
function neededScrim(light: ArtLightMap, text: TextChoice): { alpha: number; contrast: number } {
  if (worstContrast(light, text, 0) >= 4.5) return { alpha: 0, contrast: worstContrast(light, text, 0) };
  let lo = 0;
  let hi = 1;
  for (let i = 0; i < 16; i++) {
    const mid = (lo + hi) / 2;
    if (worstContrast(light, text, mid) >= 4.5) hi = mid;
    else lo = mid;
  }
  return { alpha: hi, contrast: worstContrast(light, text, hi) };
}

function pageRect(): Rect {
  const w = window.innerWidth;
  const h = window.innerHeight;
  const side = Math.min(w, h) * 0.86;
  const p = Number(position.value) / 100;
  // Hang the picture partly off the top so its light falls down the page.
  return { x: (w - side) * p, y: -side * 0.52, width: side, height: side };
}

function demoLook() {
  const page = { width: window.innerWidth, height: window.innerHeight };
  return {
    page,
    rect: pageRect(),
    cap: 0.1,
    reach: 0.5,
    floor: 0.08,
    sat: 0.44,
    r: 0.08,
    p: 2.0,
    grid: 84,
  };
}

function renderSize(): { width: number; height: number } {
  const dpr = Math.min(window.devicePixelRatio || 1, 1.5);
  const w = Math.round(window.innerWidth * dpr);
  const h = Math.round(window.innerHeight * dpr);
  const cap = 1100;
  const scale = Math.min(1, cap / Math.max(w, h));
  return { width: Math.max(64, Math.round(w * scale)), height: Math.max(64, Math.round(h * scale)) };
}

function applyTextChoice(choice: TextChoice) {
  currentText = choice;
  const isDark = choice === TEXT_DARK;
  document.body.classList.toggle("dark-text", isDark);
  lightTextBtn.setAttribute("aria-checked", String(!isDark));
  darkTextBtn.setAttribute("aria-checked", String(isDark));
  updateScrim();
}

function updateScrim() {
  if (!lastLight) return;
  const { alpha, contrast } = neededScrim(lastLight, currentText);
  scrimAlpha = alpha;
  scrim.style.background = `rgba(${currentText.scrim}, ${alpha.toFixed(3)})`;
  scrim.style.opacity = String(alpha > 0 ? 1 : 0);
  const readable = contrast >= 4.5;
  const scrimNote = alpha > 0 ? `, with a soft ${currentText === TEXT_DARK ? "light" : "dark"} wash behind the text` : "";
  textHint.textContent = readable
    ? `${currentText.name}: the weakest spot reads ${contrast.toFixed(1)}:1${scrimNote}.`
    : `${currentText.name} would fall to ${contrast.toFixed(1)}:1 on this picture. Try the other shade.`;
  (document.getElementById("text-hint") as HTMLParagraphElement).dataset.readable = String(readable);
}

function currentPictureCanvas(size: number): HTMLCanvasElement {
  const c = document.createElement("canvas");
  c.width = size;
  c.height = size;
  const ctx = c.getContext("2d")!;
  if (currentPicture === picture) {
    posters[currentPoster].draw(ctx, size);
  } else {
    // An uploaded picture: fit it inside the square, centred.
    const src = currentPicture;
    const scale = Math.min(size / src.width, size / src.height);
    const w = src.width * scale;
    const h = src.height * scale;
    ctx.drawImage(src, (size - w) / 2, (size - h) / 2, w, h);
  }
  return c;
}

function update() {
  updateQueued = false;
  const src = currentPictureCanvas(512);
  const look = demoLook();
  const light = lightFromImage(src, look);
  if (!light) return;
  lastLight = light;

  const { width, height } = renderSize();
  const back = layers.find((c) => !c.dataset.front)!;
  const front = layers.find((c) => c.dataset.front)!;
  paint(back, light, width, height);
  if (reducedMotion.matches) {
    back.style.transition = "none";
    front.style.transition = "none";
    back.style.opacity = "1";
    front.style.opacity = "0";
  } else {
    back.style.transition = "opacity 0.7s cubic-bezier(0.22,0.61,0.36,1)";
    front.style.transition = "opacity 0.7s cubic-bezier(0.22,0.61,0.36,1)";
    back.style.opacity = "1";
    front.style.opacity = "0";
  }
  delete front.dataset.front;
  back.dataset.front = "1";
  updateScrim();
  updateCode();
}

function queueUpdate() {
  if (updateQueued) return;
  updateQueued = true;
  requestAnimationFrame(update);
}

function updateCode() {
  const look = demoLook();
  const p = Number(position.value);
  codeSample.textContent = `import { lightFromImage, paint } from "artlight";

const picture = new Image();
picture.src = "picture.png";
await picture.decode();

const page = { width: window.innerWidth, height: window.innerHeight };
const light = lightFromImage(picture, {
  page,
  rect: { x: (page.width - page.height * 0.86) * ${(p / 100).toFixed(2)}, y: -page.height * 0.45,
          width: page.height * 0.86, height: page.height * 0.86 },
  cap: ${look.cap}, reach: ${look.reach}, floor: ${look.floor},
  sat: ${look.sat}, r: ${look.r}, p: ${look.p}, grid: ${look.grid},
});

const canvas = document.querySelector("#light");
paint(canvas, light); // sized to window.innerWidth x window.innerHeight`;
}

function selectPoster(index: number) {
  currentPoster = index;
  currentPicture = picture;
  pictureName = posters[index].title;
  nameEl.textContent = pictureName;
  drawPosterToFrame();
  document.querySelectorAll<HTMLButtonElement>("#strip button").forEach((b, i) => {
    b.setAttribute("aria-current", String(i === index));
  });
  queueUpdate();
}

function drawPosterToFrame() {
  const ctx = picture.getContext("2d")!;
  const size = picture.width;
  ctx.clearRect(0, 0, size, size);
  posters[currentPoster].draw(ctx, size);
}

function useUploadedImage(img: HTMLImageElement, name: string) {
  const holder = document.createElement("canvas");
  holder.width = img.naturalWidth;
  holder.height = img.naturalHeight;
  holder.getContext("2d")!.drawImage(img, 0, 0);
  currentPicture = holder;
  pictureName = name;
  nameEl.textContent = name;
  // Show it in the frame, fitted.
  const ctx = picture.getContext("2d")!;
  const size = picture.width;
  ctx.clearRect(0, 0, size, size);
  const scale = Math.min(size / img.naturalWidth, size / img.naturalHeight);
  const w = img.naturalWidth * scale;
  const h = img.naturalHeight * scale;
  ctx.drawImage(img, (size - w) / 2, (size - h) / 2, w, h);
  document.querySelectorAll<HTMLButtonElement>("#strip button").forEach((b) => b.setAttribute("aria-current", "false"));
  queueUpdate();
}

// Poster strip
posters.forEach((poster, i) => {
  const btn = document.createElement("button");
  btn.type = "button";
  btn.setAttribute("role", "listitem");
  btn.setAttribute("aria-label", `${poster.title}, ${poster.line}`);
  btn.setAttribute("aria-current", String(i === 0));
  const c = document.createElement("canvas");
  c.width = 160;
  c.height = 160;
  c.setAttribute("aria-hidden", "true");
  poster.draw(c.getContext("2d")!, 160);
  const sr = document.createElement("span");
  sr.className = "sr";
  sr.textContent = poster.title;
  btn.append(c, sr);
  btn.addEventListener("click", () => selectPoster(i));
  strip.appendChild(btn);
});

// Picture picking and dropping
pickBtn.addEventListener("click", () => fileInput.click());
fileInput.addEventListener("change", () => {
  const file = fileInput.files?.[0];
  if (file) loadFile(file);
  fileInput.value = "";
});

function loadFile(file: File) {
  if (!file.type.startsWith("image/")) return;
  const url = URL.createObjectURL(file);
  const img = new Image();
  img.onload = () => {
    useUploadedImage(img, file.name.replace(/\.[^.]+$/, "") || "Your picture");
    URL.revokeObjectURL(url);
  };
  img.onerror = () => {
    copyState.textContent = "That file could not be read as an image.";
    URL.revokeObjectURL(url);
  };
  img.src = url;
}

let dragDepth = 0;
window.addEventListener("dragenter", (e) => {
  if (!e.dataTransfer?.types.includes("Files")) return;
  e.preventDefault();
  dragDepth += 1;
  frame.classList.add("drag");
});
window.addEventListener("dragover", (e) => {
  if (!e.dataTransfer?.types.includes("Files")) return;
  e.preventDefault();
  e.dataTransfer.dropEffect = "copy";
});
window.addEventListener("dragleave", () => {
  dragDepth = Math.max(0, dragDepth - 1);
  if (dragDepth === 0) frame.classList.remove("drag");
});
window.addEventListener("drop", (e) => {
  e.preventDefault();
  dragDepth = 0;
  frame.classList.remove("drag");
  const file = e.dataTransfer?.files?.[0];
  if (file) loadFile(file);
});

// Position slider
position.addEventListener("input", () => {
  positionOut.textContent = `${position.value}%`;
  queueUpdate();
});

// Text shade
lightTextBtn.addEventListener("click", () => applyTextChoice(TEXT_LIGHT));
darkTextBtn.addEventListener("click", () => applyTextChoice(TEXT_DARK));
const radios = [lightTextBtn, darkTextBtn];
function radioKey(e: KeyboardEvent) {
  if (e.key === "ArrowLeft" || e.key === "ArrowUp" || e.key === "ArrowRight" || e.key === "ArrowDown") {
    e.preventDefault();
    const next = currentText === TEXT_LIGHT ? TEXT_DARK : TEXT_LIGHT;
    applyTextChoice(next);
    (next === TEXT_LIGHT ? lightTextBtn : darkTextBtn).focus();
  }
}
radios.forEach((r) => r.addEventListener("keydown", radioKey));

// Copy code
copyBtn.addEventListener("click", async () => {
  const text = codeSample.textContent ?? "";
  try {
    await navigator.clipboard.writeText(text);
    copyState.textContent = "Copied to the clipboard.";
  } catch {
    const range = document.createRange();
    range.selectNodeContents(codeSample);
    const sel = window.getSelection();
    sel?.removeAllRanges();
    sel?.addRange(range);
    const ok = document.execCommand?.("copy");
    copyState.textContent = ok ? "Copied to the clipboard." : "Select the code and copy it.";
  }
  window.setTimeout(() => { copyState.textContent = ""; }, 3200);
});

// First paint and resize
window.addEventListener("resize", queueUpdate);
reducedMotion.addEventListener("change", queueUpdate);
if (document.fonts?.ready) document.fonts.ready.then(queueUpdate);
drawPosterToFrame();
selectPoster(0);
lightBox.classList.add("ready");
