# Rune Note

Rune Note is a private Android note app for writing by hand. The writing feel comes first; everything else serves it.

## What makes it special?

1. **Ink never waits.** Touch, drawing and saving happen in Kotlin. JavaScript sends settings and receives events, and is never in the path of a stroke.
2. **Notes are never lost.** Pages save themselves within a second of each change and when the app leaves the screen. Deleting goes through the trash.
3. **Offline.** The only download is the handwriting model, once per language.

## Expo has changed, do not trust your training data

Read the `expo` major version in `package.json` and use the matching docs at `https://docs.expo.dev/versions/v<major>.0.0/`.

## Easy ways to break things here

1. **Hermes is behind TypeScript.** `toSorted`, `toSpliced` and `Array.with` pass the type check and crash on the device. Use `src/lib/arrays.ts`.
2. **Changing the ink file format.** `PageStore.kt` writes a version number. Old files must keep opening.
3. **Changing the signing key.** Updates stop installing, and removing the app deletes the notes. Never regenerate `.keys/`.
4. **Hand-editing `android/`.** It is generated. Use `app.json`, or `modules/rune-ink` for native code.
5. **Drifting tokens.** Colours live in `src/global.css` with JS copies in `src/lib/design-tokens.ts`. Change both.
6. **Prop order.** `InkEditorView` collects props and applies them together in `applyProps()`. Do not apply one in its setter.

## Verifying

- `bun run verify`, plus `./gradlew :rune-ink:testDebugUnitTest` in `android/` after Kotlin changes.
- Try ink changes on a device with a finger and, if possible, a stylus.
- Install packages with `bunx expo install <package>`.

## Where code lives

- `src/app/`: Expo Router screens only.
- `src/components/ui/`: base kit. `library/` and `editor/` hold the two halves of the app.
- `src/stores/`: Zustand. `library-store` owns notebooks and folders, `tool-store` the pens, `settings-store` the rest.
- `src/services/`: `db` (SQLite), `indexer` (reads pages in the background for search), `files` (import, export, backup).
- `modules/rune-ink/`: `InkEditorView` is the canvas, `Actions` one class per gesture, `StrokeBuilder` the stabilizer and pressure, `ShapeRecognizer` and `ShapeTemplates` draw-and-hold shapes (one outline per template), `Layers` the cached bitmaps, `Recognizer` handwriting and picture text.
- Page units are PDF points (1/72 inch), everywhere.

## Taste

- `bun`, `bun check`, `oxlint`, `oxfmt`. No `any`.
- Uniwind `className` with theme tokens. No raw colours, no `StyleSheet`.
- Avoid `useEffect` unless syncing with something outside React, and say why.
- Covers, icon and artwork are our own. Keep it that way.
