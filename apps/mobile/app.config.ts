import type { ConfigContext, ExpoConfig } from "expo/config";
import { withExpoPlist } from "expo/config-plugins";

const DEFAULT_OTA_URL = "https://rihanotes.nexzen.sh/api/updates";

/** JS updates are only published for Android, so an iPad must not look for them. */
const withoutIosUpdates = (config: ExpoConfig) =>
	withExpoPlist(config, (plist) => {
		plist.modResults.EXUpdatesEnabled = false;
		return plist;
	});

/**
 * Adds what app.json cannot hold: the version of this build and the OTA update settings.
 * `scripts/build-apk.ts` sets APP_VERSION; Android's versionCode follows from it so it always goes up.
 */
export default ({ config }: ConfigContext): ExpoConfig => {
	const version = process.env.APP_VERSION ?? config.version ?? "0.0.0";
	const [major = 0, minor = 0, patch = 0] = version.split(".").map(Number);
	return withoutIosUpdates({
		...config,
		name: config.name ?? "Riha Notes",
		slug: config.slug ?? "riha-notes",
		version,
		runtimeVersion: { policy: "fingerprint" },
		updates: {
			url: process.env.OTA_UPDATE_URL ?? DEFAULT_OTA_URL,
			enabled: true,
			// JS checks on launch and foreground only when automatic updates are enabled.
			checkAutomatically: "NEVER",
			fallbackToCacheTimeout: 0,
			codeSigningCertificate: "./certs/certificate.pem",
			codeSigningMetadata: {
				keyid: "main",
				alg: "rsa-v1_5-sha256",
			},
			// Blank the per-install ID and fatal error text that expo-updates sends by default.
			requestHeaders: {
				"EAS-Client-ID": "",
				"Expo-Fatal-Error": "",
			},
		},
		android: {
			...config.android,
			versionCode: major * 1_000_000 + minor * 1_000 + patch,
		},
	});
};
