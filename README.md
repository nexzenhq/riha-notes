# Rune Note

A handwriting-first note app for Android tablets and phones. No account, no subscription, no server: everything stays on the device.

## Build the APK

```sh
bun install
bun run apk            # dist/RuneNote-<version>.apk, for sharing
bun run apk --arm64    # faster, for testing on recent devices
```

Needs JDK 17 (`JAVA_HOME`) and the Android SDK (`ANDROID_HOME`).

The first build creates the signing key in `.keys/`. **Back that folder up.** Android only installs an update over the old app when both are signed with the same key, and it is not in git.

## Develop

```sh
bun run android   # development build on a connected device
bun run verify    # format, lint, types, unused code, tests
cd android && ./gradlew :rune-ink:testDebugUnitTest   # ink maths
```

Expo Go does not work, because the drawing surface is native code.

## How it fits together

| Part                                                      | Where                                          |
| --------------------------------------------------------- | ---------------------------------------------- |
| Drawing, zooming, selection, saving ink, recognition, PDF | `modules/rune-ink` (Kotlin)                    |
| Library, toolbar, menus, settings                         | `src` (React Native)                           |
| Notebooks, folders, search index                          | SQLite, `src/services/db.ts`                   |
| Ink                                                       | One small binary file per page, `PageStore.kt` |

See `AGENTS.md` for the details.
