import { join } from "node:path";

import { createFingerprintAsync } from "expo/fingerprint";

const mobileRoot = join(import.meta.dir, "..");

/**
 * Computes the Android native fingerprint using the same managed-workflow options
 * as expo-updates during a release build. Refuses to return a hash if Expo
 * autolinking failed to include our local native module.
 */
export const getAndroidFingerprint = async (
	projectRoot = mobileRoot,
): Promise<string> => {
	const result = await createFingerprintAsync(projectRoot, {
		platforms: ["android"],
		ignorePaths: ["android/**/*", "ios/**/*"],
	});
	const hasRihaInk = result.sources.some(
		(source) =>
			source.reasons?.includes("expoAutolinkingAndroid") &&
			source.type === "dir" &&
			source.filePath === "modules/riha-ink/android",
	);
	if (!hasRihaInk) {
		throw new Error(
			"Native fingerprint did not include modules/riha-ink/android; refusing to compute an unsafe runtimeVersion",
		);
	}
	return result.hash;
};

if (import.meta.main) {
	console.log(await getAndroidFingerprint());
}
