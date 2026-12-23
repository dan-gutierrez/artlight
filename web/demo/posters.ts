/**
 * Six posters drawn in code. Each is a function that paints a square canvas at
 * any size, so the same drawing is crisp at any resolution. All titles and
 * artworks are invented.
 */

export interface Poster {
  id: string;
  title: string;
  line: string;
  draw: (ctx: CanvasRenderingContext2D, size: number) => void;
}

type C = CanvasRenderingContext2D;

function background(ctx: C, size: number, from: string, to: string, angle = 135): void {
  const a = (angle * Math.PI) / 180;
  const dx = Math.cos(a), dy = Math.sin(a);
  const g = ctx.createLinearGradient(size / 2 - dx * size * 0.7, size / 2 - dy * size * 0.7,
                                     size / 2 + dx * size * 0.7, size / 2 + dy * size * 0.7);
  g.addColorStop(0, from);
  g.addColorStop(1, to);
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, size, size);
}

function circle(ctx: C, x: number, y: number, r: number, fill: string | CanvasGradient): void {
  ctx.beginPath();
  ctx.arc(x, y, r, 0, Math.PI * 2);
  ctx.fillStyle = fill;
  ctx.fill();
}

function title(ctx: C, size: number, big: string, small: string, ink: string, x = size * 0.09, y = size * 0.84): void {
  ctx.fillStyle = ink;
  ctx.textBaseline = "alphabetic";
  ctx.font = `700 ${Math.round(size * 0.105)}px Georgia, "Times New Roman", serif`;
  ctx.fillText(big, x, y);
  ctx.font = `600 ${Math.round(size * 0.032)}px system-ui, -apple-system, "Segoe UI", sans-serif`;
  ctx.globalAlpha = 0.82;
  ctx.fillText(small.toUpperCase(), x + 2, y + size * 0.065);
  ctx.globalAlpha = 1;
}

/** A sunset in burnt orange, rose and deep plum, with a low gold sun. */
function emberDusk(ctx: C, s: number): void {
  background(ctx, s, "#2b0b2e", "#e8562a", 160);
  const g = ctx.createLinearGradient(0, s * 0.35, 0, s);
  g.addColorStop(0, "rgba(255,150,60,0)");
  g.addColorStop(0.55, "rgba(255,140,60,0.55)");
  g.addColorStop(1, "rgba(40,10,40,0.92)");
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, s, s);
  const sun = ctx.createRadialGradient(s * 0.68, s * 0.5, s * 0.02, s * 0.68, s * 0.5, s * 0.3);
  sun.addColorStop(0, "#fff1b8");
  sun.addColorStop(0.45, "#ffb347");
  sun.addColorStop(1, "rgba(255,150,60,0)");
  circle(ctx, s * 0.68, s * 0.5, s * 0.3, sun);
  circle(ctx, s * 0.68, s * 0.5, s * 0.12, "#ffe9a8");
  ctx.fillStyle = "rgba(30,8,32,0.88)";
  ctx.beginPath();
  ctx.moveTo(0, s * 0.78);
  ctx.quadraticCurveTo(s * 0.3, s * 0.64, s * 0.58, s * 0.8);
  ctx.quadraticCurveTo(s * 0.8, s * 0.9, s, s * 0.76);
  ctx.lineTo(s, s);
  ctx.lineTo(0, s);
  ctx.closePath();
  ctx.fill();
  title(ctx, s, "Ember Dusk", "a film by R. Vale", "#ffe9c9");
}

/** Deep sea teal with a slow wave of light green and a pale moon. */
function tideGlass(ctx: C, s: number): void {
  background(ctx, s, "#04202e", "#0f6b74", 120);
  for (let i = 0; i < 5; i++) {
    const y = s * (0.32 + i * 0.11);
    const g = ctx.createLinearGradient(0, y - s * 0.08, 0, y + s * 0.08);
    g.addColorStop(0, "rgba(120,230,210,0)");
    g.addColorStop(0.5, `rgba(${90 + i * 18},${220 - i * 12},${200 - i * 8},${0.42 - i * 0.05})`);
    g.addColorStop(1, "rgba(120,230,210,0)");
    ctx.fillStyle = g;
    ctx.beginPath();
    ctx.moveTo(0, y);
    for (let x = 0; x <= s; x += s / 40) {
      ctx.lineTo(x, y + Math.sin((x / s) * Math.PI * 3 + i * 0.9) * s * 0.045);
    }
    ctx.lineTo(s, y + s * 0.09);
    ctx.lineTo(0, y + s * 0.09);
    ctx.closePath();
    ctx.fill();
  }
  const moon = ctx.createRadialGradient(s * 0.26, s * 0.24, s * 0.01, s * 0.26, s * 0.24, s * 0.18);
  moon.addColorStop(0, "#eafff8");
  moon.addColorStop(0.6, "#b9f2e4");
  moon.addColorStop(1, "rgba(185,242,228,0)");
  circle(ctx, s * 0.26, s * 0.24, s * 0.18, moon);
  circle(ctx, s * 0.26, s * 0.24, s * 0.085, "#f4fffb");
  title(ctx, s, "Tide Glass", "an original score", "#d9fff6");
}

/** A pale cream field with a single gold ring and soft apricot light. */
function paperSun(ctx: C, s: number): void {
  background(ctx, s, "#fbf3e2", "#f3d9b1", 150);
  const glow = ctx.createRadialGradient(s * 0.5, s * 0.44, s * 0.02, s * 0.5, s * 0.44, s * 0.46);
  glow.addColorStop(0, "rgba(255,214,140,0.9)");
  glow.addColorStop(1, "rgba(255,214,140,0)");
  circle(ctx, s * 0.5, s * 0.44, s * 0.46, glow);
  ctx.lineWidth = s * 0.035;
  ctx.strokeStyle = "#c98a3c";
  ctx.beginPath();
  ctx.arc(s * 0.5, s * 0.44, s * 0.24, 0, Math.PI * 2);
  ctx.stroke();
  ctx.lineWidth = s * 0.008;
  ctx.strokeStyle = "rgba(120,80,30,0.55)";
  for (let i = 0; i < 24; i++) {
    const a = (i / 24) * Math.PI * 2;
    ctx.beginPath();
    ctx.moveTo(s * 0.5 + Math.cos(a) * s * 0.29, s * 0.44 + Math.sin(a) * s * 0.29);
    ctx.lineTo(s * 0.5 + Math.cos(a) * s * 0.34, s * 0.44 + Math.sin(a) * s * 0.34);
    ctx.stroke();
  }
  title(ctx, s, "Paper Sun", "letters set to music", "#4a2f16");
}

/** A night city in deep indigo with lit amber windows. */
function afterRain(ctx: C, s: number): void {
  background(ctx, s, "#0a0f2a", "#1d2f6b", 170);
  let seed = 7;
  const rand = () => {
    seed = (seed * 16807) % 2147483647;
    return seed / 2147483647;
  };
  for (let i = 0; i < 36; i++) {
    const x = rand() * s, y = rand() * s * 0.5, r = rand() * s * 0.004 + s * 0.002;
    circle(ctx, x, y, r, `rgba(200,220,255,${0.3 + rand() * 0.5})`);
  }
  const base = s * 0.98;
  let x = 0;
  while (x < s) {
    const w = s * (0.06 + rand() * 0.08);
    const h = s * (0.16 + rand() * 0.38);
    ctx.fillStyle = `rgb(${8 + Math.floor(rand() * 10)},${14 + Math.floor(rand() * 14)},${40 + Math.floor(rand() * 30)})`;
    ctx.fillRect(x, base - h, w, h);
    for (let wy = base - h + s * 0.02; wy < base - s * 0.02; wy += s * 0.035) {
      for (let wx = x + s * 0.012; wx < x + w - s * 0.015; wx += s * 0.026) {
        if (rand() > 0.45) {
          ctx.fillStyle = `rgba(255,${180 + Math.floor(rand() * 50)},${90 + Math.floor(rand() * 60)},${0.75 + rand() * 0.25})`;
          ctx.fillRect(wx, wy, s * 0.012, s * 0.018);
        }
      }
    }
    x += w;
  }
  title(ctx, s, "After Rain", "night sessions", "#ffd9a0");
}

/** A single rose-red disc on a warm charcoal field, with a thin pale frame. */
function roseSignal(ctx: C, s: number): void {
  background(ctx, s, "#1a1518", "#2a1c22", 90);
  const g = ctx.createRadialGradient(s * 0.5, s * 0.42, s * 0.02, s * 0.5, s * 0.42, s * 0.36);
  g.addColorStop(0, "#ff6b8a");
  g.addColorStop(0.5, "#e81e4d");
  g.addColorStop(1, "#8e0c2c");
  circle(ctx, s * 0.5, s * 0.42, s * 0.26, g);
  for (let i = 1; i <= 3; i++) {
    ctx.lineWidth = s * 0.004 * i;
    ctx.strokeStyle = `rgba(255,170,190,${0.38 / i})`;
    ctx.beginPath();
    ctx.arc(s * 0.5, s * 0.42, s * (0.26 + i * 0.06), 0, Math.PI * 2);
    ctx.stroke();
  }
  ctx.strokeStyle = "rgba(255,230,235,0.55)";
  ctx.lineWidth = s * 0.006;
  ctx.strokeRect(s * 0.05, s * 0.05, s * 0.9, s * 0.9);
  title(ctx, s, "Rose Signal", "late night radio", "#ffe4ea");
}

/** A violet and green field split by a bright diagonal. */
function violetField(ctx: C, s: number): void {
  background(ctx, s, "#3b1d6e", "#1f4d3a", 45);
  ctx.save();
  ctx.beginPath();
  ctx.moveTo(0, 0);
  ctx.lineTo(s, 0);
  ctx.lineTo(0, s);
  ctx.closePath();
  const g = ctx.createLinearGradient(0, 0, s, s);
  g.addColorStop(0, "rgba(190,120,255,0.9)");
  g.addColorStop(0.55, "rgba(120,80,220,0.7)");
  g.addColorStop(1, "rgba(60,160,120,0.2)");
  ctx.fillStyle = g;
  ctx.fill();
  ctx.restore();
  ctx.strokeStyle = "rgba(240,220,255,0.9)";
  ctx.lineWidth = s * 0.012;
  ctx.beginPath();
  ctx.moveTo(s, 0);
  ctx.lineTo(0, s);
  ctx.stroke();
  for (let i = 0; i < 7; i++) {
    const r = s * (0.03 + i * 0.018);
    ctx.strokeStyle = `rgba(${140 + i * 14},${220 - i * 10},${160 + i * 10},${0.7 - i * 0.07})`;
    ctx.lineWidth = s * 0.005;
    ctx.beginPath();
    ctx.arc(s * 0.78, s * 0.24, r, 0, Math.PI * 2);
    ctx.stroke();
  }
  title(ctx, s, "Violet Field", "studies in green", "#f0e6ff");
}

export const posters: Poster[] = [
  { id: "ember-dusk", title: "Ember Dusk", line: "Warm poster", draw: emberDusk },
  { id: "tide-glass", title: "Tide Glass", line: "Cool poster", draw: tideGlass },
  { id: "paper-sun", title: "Paper Sun", line: "Pale poster", draw: paperSun },
  { id: "after-rain", title: "After Rain", line: "Dark poster", draw: afterRain },
  { id: "rose-signal", title: "Rose Signal", line: "One colour", draw: roseSignal },
  { id: "violet-field", title: "Violet Field", line: "Two cool hues", draw: violetField },
];
