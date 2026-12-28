import { existsSync } from "node:fs";
import { copyFile, mkdir } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";

import { $ } from "bun";

import { getAndroidFingerprint } from "./fingerprint.ts";

/**
 * Builds a signed, shareable APK into apps/mobile/dist/, for 64-bit devices (see `buildArchs` in app.json).
 * Every build must use the same keystore, or Android refuses to update the installed app, so
 * keep .keys/ safe. Set APP_VERSION to build a version other than the next one.
 */
const root = join(import.meta.dir, "..");
/** At the top of the repo and not in git. */
const keys = join(root, "../../.keys");
const keystore = join(keys, "release.keystore");
const passwordFile = join(keys, "password.txt");

/** The one after the last release tag, or the one in app.json if that is higher. */
const nextVersion = async () => {
	const { version } = (await Bun.file(join(root, "app.json")).json()).expo;
	const tags = (await $`git tag --list ${"v*"}`.cwd(root).text()).split("\n");
	const released = tags
		.map((tag) => tag.slice(1))
		.filter((tag) => /^\d+\.\d+\.\d+$/.test(tag))
		.sort(Bun.semver.order)
		.at(-1);
	if (!released || Bun.semver.order(version, released) > 0) return String(version);
	const [major, minor, patch] = released.split(".");
	return `${major}.${minor}.${Number(patch) + 1}`;
};
const version = process.env.APP_VERSION ?? (await nextVersion());
const fingerprint =
	process.env.EXPO_UPDATES_FINGERPRINT_OVERRIDE ?? (await getAndroidFingerprint(root));

const env = {
	...process.env,
	JAVA_HOME:
		process.env.JAVA_HOME ??
		"/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home",
	ANDROID_HOME: process.env.ANDROID_HOME ?? join(homedir(), "Library/Android/sdk"),
	NODE_ENV: "production",
	APP_VERSION: version,
	// Pin the fingerprint baked into assets/fingerprint so it matches what release.yml publishes.
	EXPO_UPDATES_FINGERPRINT_OVERRIDE: fingerprint,
};

if (!existsSync(keystore)) {
	// Publishing with a new key would lock everyone out of updates.
	if (process.env.CI) throw new Error("The signing key is missing");
	await mkdir(keys, { recursive: true });
	await Bun.write(passwordFile, crypto.randomUUID());
	const password = await Bun.file(passwordFile).text();
	await $`${env.JAVA_HOME}/bin/keytool -genkeypair -keystore ${keystore} -storepass ${password} -keypass ${password} -alias rune -keyalg RSA -keysize 2048 -validity 10000 -dname CN=RihaNotes`.quiet();
}
const password = await Bun.file(passwordFile).text();

// Low priority, three cores and no leftover Gradle process, so the Mac stays usable.
await $`bunx expo prebuild -p android --no-install`.cwd(root).env(env);
await $`nice -n 15 ./gradlew :app:assembleRelease --no-daemon --max-workers=3 --console=plain -q -Pandroid.injected.signing.store.file=${keystore} -Pandroid.injected.signing.store.password=${password} -Pandroid.injected.signing.key.alias=rune -Pandroid.injected.signing.key.password=${password}`
	.cwd(join(root, "android"))
	.env(env);

const output = join(root, "dist", `RihaNotes-${version}.apk`);
await mkdir(join(root, "dist"), { recursive: true });
await copyFile(
	join(root, "android/app/build/outputs/apk/release/app-release.apk"),
	output,
);
console.log(`\n${output}`);
