import type { ConfigContext, ExpoConfig } from "expo/config";

/**
 * Adds what app.json cannot hold: the version of this build. `scripts/build-apk.ts` sets
 * APP_VERSION. Android's own version number follows from it, so it always goes up.
 */
export default ({ config }: ConfigContext): ExpoConfig => {
	const version = process.env.APP_VERSION ?? config.version ?? "0.0.0";
	const [major = 0, minor = 0, patch = 0] = version.split(".").map(Number);
	return {
		...config,
		name: config.name ?? "Riha Notes",
		slug: config.slug ?? "riha-notes",
		version,
		android: {
			...config.android,
			versionCode: major * 1_000_000 + minor * 1_000 + patch,
		},
	};
};
