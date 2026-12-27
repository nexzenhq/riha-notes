# Rune Note

A free, open source handwriting app for Android tablets and phones. No account, no subscription, no server: everything stays on the device, unless you turn on the daily backup to your own Google Drive.

## Build the APK

```sh
bun install
bun run apk    # apps/mobile/dist/RuneNote-<version>.apk, for 64-bit devices
```

Needs JDK 17 (`JAVA_HOME`) and the Android SDK (`ANDROID_HOME`).

The first build creates the signing key in `.keys/`. **Back that folder up.** Android only installs an update over the old app when both are signed with the same key, and it is not in git.

### If the signing key is lost

Backups do not depend on the key, so notes can still move to an app signed with a new one:

1. **On the tablet, before removing the old app:** Settings, "Back up everything". Removing the app deletes its notes. Send the file somewhere else too.
2. Run `bun run apk`. It makes a new key when `.keys/` is missing.
3. Get the new key's SHA-1:
   ```sh
   "$JAVA_HOME/bin/keytool" -list -v -keystore .keys/release.keystore -storepass "$(cat .keys/password.txt)" | grep SHA1
   ```
4. In the Google Cloud project `rune-note`, under Clients, add an Android client with the package `com.nexzen.runenote` and that SHA-1. It has to be the same project, because Drive only shows the app files made by its own project.
5. Remove the old app, install the new one, then use "Restore a backup" or "Restore from Google Drive".

Without step 4 the Drive login fails. The backups are still normal files in the "Rune Note" folder in Drive, so you can download one and open it with "Restore a backup".

## Develop

```sh
bun run android   # development build on a connected device
bun run verify    # format, lint, types, unused code, tests
bun run dev:web   # the website, runenote.nexzen.sh
cd apps/mobile/android && ./gradlew :rune-ink:testDebugUnitTest   # ink maths
```

Expo Go does not work, because the drawing surface is native code.

## How it fits together

| Part                                                      | Where                                          |
| --------------------------------------------------------- | ---------------------------------------------- |
| Drawing, zooming, selection, saving ink, recognition, PDF | `apps/mobile/modules/rune-ink` (Kotlin)        |
| Library, toolbar, menus, settings                         | `apps/mobile/src` (React Native)               |
| Website and privacy policy                                | `apps/web` (Astro)                             |
| Notebooks, folders, search index                          | SQLite, `apps/mobile/src/services/db.ts`       |
| Ink                                                       | One small binary file per page, `PageStore.kt` |

See `AGENTS.md` for the details.

## License

GPL-3.0
