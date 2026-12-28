import { existsSync } from "node:fs";
import { copyFile, mkdir, rm } from "node:fs/promises";
import { join } from "node:path";

import { $ } from "bun";
import { getConfig } from "expo/config";

import { getAndroidFingerprint } from "./fingerprint.ts";
import {
	buildManifestFromExport,
	createSignedEnvelope,
	type ExportMetadata,
} from "./ota.ts";

/**
 * Exports an Android JS bundle, stages flat upload files, and writes a signed Expo Updates v1
 * envelope to `apps/mobile/dist/ota/`.
 *
 * Usage:
 *   bun scripts/build-ota.ts --assets-base-url https://github.com/nexzenhq/riha-notes/releases/download/<tag>
 */
const mobileRoot = join(import.meta.dir, "..");
const repoRoot = join(mobileRoot, "../..");

const readArg = (flag: string): string | undefined => {
	const index = process.argv.indexOf(flag);
	return index >= 0 ? process.argv[index + 1] : undefined;
};

const assetsBaseUrl = readArg("--assets-base-url") ?? process.env.OTA_ASSETS_BASE_URL;
if (!assetsBaseUrl) {
	throw new Error("Pass --assets-base-url <url> or set OTA_ASSETS_BASE_URL");
}

const privateKeyPath =
	readArg("--private-key") ??
	process.env.OTA_PRIVATE_KEY_PATH ??
	join(repoRoot, ".keys/ota/private-key.pem");
const certPath = join(mobileRoot, "certs/certificate.pem");

if (!existsSync(privateKeyPath)) {
	throw new Error(`Missing OTA signing key at ${privateKeyPath}`);
}
if (!existsSync(certPath)) {
	throw new Error(`Missing OTA public certificate at ${certPath}`);
}

const outDir = join(mobileRoot, "dist/ota");
const exportDir = join(outDir, "export");
const uploadDir = join(outDir, "upload");

await rm(outDir, { recursive: true, force: true });
await mkdir(uploadDir, { recursive: true });

const runtimeVersion =
	readArg("--runtime-version") ?? (await getAndroidFingerprint(mobileRoot));
const sourceTag = readArg("--source-tag");

await $`bunx expo export --platform android --output-dir ${exportDir}`
	.cwd(mobileRoot)
	.env({ ...process.env, NODE_ENV: "production", EXPO_NO_TELEMETRY: "1" });

const metadata = (await Bun.file(
	join(exportDir, "metadata.json"),
).json()) as ExportMetadata;
const { exp: expoClient } = getConfig(mobileRoot, {
	isPublicConfig: true,
	skipSDKVersionRequirement: true,
});

const { manifest, files } = await buildManifestFromExport({
	exportDir,
	metadata,
	runtimeVersion,
	assetsBaseUrl,
	expoClient: expoClient as unknown as Record<string, unknown>,
});

for (const file of files) {
	await copyFile(file.sourcePath, join(uploadDir, file.uploadName));
}

const [privateKeyPem, certPem] = await Promise.all([
	Bun.file(privateKeyPath).text(),
	Bun.file(certPath).text(),
]);
const envelope = createSignedEnvelope(manifest, privateKeyPem, certPem, sourceTag);

await Bun.write(join(outDir, "envelope.json"), JSON.stringify(envelope));
await Bun.write(
	join(outDir, "summary.json"),
	JSON.stringify(
		{
			id: envelope.id,
			runtimeVersion: envelope.runtimeVersion,
			createdAt: manifest.createdAt,
			files: files.length,
			bundleBytes: files[0]?.size ?? 0,
		},
		null,
		2,
	),
);

console.log(
	`\nOTA ready: id=${envelope.id} runtimeVersion=${envelope.runtimeVersion} files=${files.length}`,
);
