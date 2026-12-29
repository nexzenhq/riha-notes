# Releasing & Rolling Back

## Release
1. Merge changes into `dev`, then open and merge a PR from `dev` into `main`.
2. `.github/workflows/release.yml` compares the native fingerprint to `latest.json`:
   - Same fingerprint (JS/UI only): signs and publishes a ~6 MB OTA under `ota-*` and updates `ota-rv-<fingerprint>`. Apps check at most once every 48h (or immediately in Settings), back up to Drive, and apply it.
   - Different fingerprint (Kotlin, packages, saved-data files, or higher `version` in `app.json`): builds and publishes a full APK under `v<version>` and updates `latest.json`.
3. Force a specific release type anytime: `gh workflow run release.yml --ref main -f kind=apk` (or `ota`).

## Roll back an OTA
1. Run one of the root scripts (triggers `.github/workflows/rollback-ota.yml` on `main`):
   - `bun run rollback:ota` (or `previous`): re-signs the OTA right before the broken one.
   - `bun run rollback:ota embedded`: reverts devices to the APK's built-in JS bundle.
   - `bun run rollback:ota ota-<tag>`: re-signs a specific `ota-*` tag (validates fingerprint first).
2. Boot-crash bugs auto-revert on device via `expo-updates` without waiting for CI.
3. Revert the bad commit on `dev` -> `main` afterward so the next merge does not re-ship it.

## Roll back an APK
1. Run `bun run rollback:apk` (or `bun run rollback:apk v1.2.1`) to move GitHub's `Latest` release back to the last good APK, stopping new installs immediately.
2. Android blocks version downgrades for devices already on the bad APK. Revert the bad commit on `dev` -> `main`, then run `gh workflow run release.yml --ref main -f kind=apk` to ship the next patch APK (`v<next>`) over it.

## Keys
- Keep `.keys/` backed up offline (APK keystore + OTA private key). Secrets live only in GitHub's `main`-locked `release` environment (`SIGNING_KEYSTORE`, `SIGNING_PASSWORD`, `OTA_SIGNING_KEY`).
