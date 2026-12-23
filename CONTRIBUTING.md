# Contributing

Thanks for taking a look. A few notes so changes stay small and predictable.

## Development

- Swift: `swift test` in the package folder. The package builds for iOS,
  macOS and tvOS.
- Web: in `web/`, run `npm install`, then `npm test` and `npm run build`.
  `npm run dev` starts the demo page.

## Changing the light

The light is defined by `ArtworkLightMap.room()` in Swift and by `room()` in
`web/src/index.ts`. They must give the same numbers.

If you change the maths, numbers or defaults:

1. Run `swift run FixtureWriter` from the package folder to rewrite
   `fixtures/light-room.json`.
2. Make the same change in both versions.
3. Run `swift test` and, in `web/`, `npm test`. The shared fixtures fail if the
   two versions drift more than 1.5 of 255 per channel.

Do not edit `fixtures/light-room.json` by hand. It is generated.

## Tests

- Keep tests independent of private files. Use generated pictures or the
  shared fixtures.
- Add a test for a behaviour change, or say in the pull request why one is not
  practical.

## Style

- Plain words in comments and docs. Say what the code does.
- No runtime dependencies in `web/src`. The library is meant to be small and
  tree-shakeable.
- One change per pull request.

## Pull requests

- Describe what changed and how you checked it.
- Say if a fixture or the demo changes.
