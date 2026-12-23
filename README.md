# ArtLight

ArtLight lights a whole page from any picture: a poster, an album cover, a photo.

**[Try it in your browser](https://dan-gutierrez.github.io/artlight/)**

![demo](docs/demo.png)

## What it does

Given a picture and the page behind it, ArtLight works out the light the
picture throws on every part of the page. The picture is treated as a grid of
small lamps; every cell of the page adds up their light, near parts more than
far ones, in linear light. The result is a small grid of colours, which you
draw blurred and slightly dithered so large flat areas do not show bands.

You get three things:

- **Swift** (iOS 16, macOS 14, tvOS 16): `ArtworkLightMap.room()` returns the
  grid; `makeCGImage()` gives you a `CGImage` ready to draw. `ArtworkLight`
  reads three accent colours from a picture, and `ArtworkPalette` builds a
  contrast-checked theme from one.
- **TypeScript, no runtime dependencies**: `lightFromImage(img, ...)` returns
  the same grid, `paint(canvas, light)` draws it, `toCSS(light)` gives a simple
  gradient fallback.
- **A demo page** (`web/demo/`) that takes a picture from your device (it never
  leaves the browser) and lights the whole page with it. A poster strip shows
  six posters drawn in code.

## Install

Swift, with Swift Package Manager:

```swift
.package(url: "https://github.com/dan-gutierrez/artlight.git", from: "0.1.0")
```

Web, from a clone of the repository (the package is not on npm):

```
git clone https://github.com/dan-gutierrez/artlight.git
cd artlight/web
npm ci
npm run build
```

That writes the library to `web/dist/index.js` with its types in
`web/dist/index.d.ts`. Import from that file, or install the folder into your
own project with `npm install ../artlight/web` (build it first).

Or copy `web/src/index.ts` into your project. It has no dependencies.

## Run the demo

```
cd web
npm install
npm run dev
```

Then open the address Vite prints (by default `http://localhost:5173`).
`npm run build` writes the library to `web/dist` (`index.js` and
`index.d.ts`) and the demo to `web/dist-demo`.

## Examples

Swift:

```swift
import ArtLight

let look = ArtworkLightMap.Look(
    size: CGSize(width: 402, height: 874),
    rect: CGRect(x: 20, y: 126, width: 362, height: 362),
    cap: 0.125, reach: 0.60, floor: 0.20, sat: 0.44, r: 0.06, p: 2.0
)
if let map = ArtworkLightMap.room(from: image, look: look),
   let lightImage = map.makeCGImage(width: 402, height: 874) {
    // Draw lightImage stretched behind your content.
}
```

TypeScript:

```ts
import { lightFromImage, paint } from "artlight";

const img = new Image();
img.src = "cover.png";
await img.decode();

const light = lightFromImage(img, {
  page: { width: innerWidth, height: innerHeight },
  rect: { x: 20, y: 126, width: 362, height: 362 },
});
const canvas = document.querySelector("canvas")!;
paint(canvas, light);
```

## How it works

1. **Reading the picture.** The picture is reduced to a 32 cell wide grid of
   linear light with a box filter. The same grid in OKLab gives each cell's
   chroma and hue. How coloured the picture is overall sets how much colour the
   page receives; a picture with almost no colour (black and white, a plain
   white cover) lights the page with warm ink light instead of a tint.
2. **Adding up the light.** Every cell of the page is the weighted sum of all
   the lamps, weight `(d^2 + soft^2)^-p`, where `d` is the distance from the
   lamp. This is a smooth fall-off, not nearest neighbour sampling, so there
   are no stripes or grey corners. Vivid parts of the picture count for more.
3. **Exposure and fall-off.** The light is exposed to the picture's own 85th
   percentile, then falls off with distance from the picture's rectangle: a
   floor far away, plus a reach set by the look. An optional dock (a `from`
   and `to` y position) dims the lower part of the page.
4. **Hue rules.** Warm light loses colour as it dims and slides toward a warm
   gold and then the ink hue, so an orange or red picture never ends in wine
   red. A picture with a real cool half (teal to violet) keeps its cool hue
   instead of the brown its warm half would become. A picture that is only
   violet and orange added together is pulled to one side so the two do not
   cancel into dull red.
5. **Solving the colour.** Each cell's hue and chroma are combined at the
   solved OKLab lightness that makes its relative luminance exactly `cap`
   times the cell's brightness. The grid is stored as linear light and as
   sRGB bytes.
6. **Drawing it.** `rendered(width:height:)` blurs the grid, resamples it with
   a bicubic filter, and adds a seeded triangular dither of plus or minus
   1.1/255. The same seed gives the same image every time.

The Swift and TypeScript versions share numeric fixtures in
`fixtures/light-room.json`, written by the Swift executable `FixtureWriter`
and read by the web tests. They agree within 1.5 of 255 per channel.

## Limits

- The grid is solved with a single fall-off model. A picture with sharp dark
  and bright regions lights the page as an average of its lamps, not as a
  projection of each pixel; very dark pictures give dim pages.
- The hue rules are heuristics tuned on a handful of synthetic and real
  pictures. They keep contrast and avoid red-brown shifts, but they are not a
  colour-managed pipeline.
- `ArtworkLight` and `ArtworkPalette` are for accents and panels, not for
  lighting a whole page.
- The web reader uses a canvas to sample the picture, so it needs a browser
  (or a canvas implementation); Node alone cannot decode images with it.
- `ArtworkLightMap.room(from: CGImage)` and `makeCGImage` are Apple platform
  only; the plain `room(pixels:look:poster:)` path is pure Swift.

## Tests

Swift, on macOS:

```
swift test
```

This also builds `FixtureWriter`. To rewrite the shared fixtures:

```
swift run FixtureWriter
```

Web:

```
cd web
npm install
npm test
npm run build
```

## License

MIT. See [LICENSE](LICENSE).
