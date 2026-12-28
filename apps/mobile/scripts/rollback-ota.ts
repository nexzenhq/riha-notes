import { existsSync } from "node:fs";
import { mkdir } from "node:fs/promises";
import { join } from "node:path";

import { getAndroidFingerprint } from "./fingerprint.ts";
import {
	createRollbackDirectiveEnvelope,
	type OtaEnvelope,
	republishManifestEnvelope,
} from "./ota.ts";

/**
 * Generates a signed rollback envelope in `apps/mobile/dist/ota/envelope.json`.
 *
 * Modes:
 *   --target embedded                  Signed `rollBackToEmbedded` directive (reverts to APK bundle)
 *   --from-envelope <path>             Re-timestamps & re-signs a previous OTA release's envelope
 */
const mobileRoot = join(import.meta.dir, "..");
const repoRoot = join(mobileRoot, "../..");

const readArg = (flag: string): string | undefined => {
	const index = process.argv.indexOf(flag);
	return index >= 0 ? process.argv[index + 1] : undefined;
};

const target = readArg("--target");
const fromEnvelopePath = readArg("--from-envelope");

if (!fromEnvelopePath && target !== "embedded") {
	throw new Error("Pass --target embedded or --from-envelope <path>");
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

const [privateKeyPem, certPem] = await Promise.all([
	Bun.file(privateKeyPath).text(),
	Bun.file(certPath).text(),
]);

const outDir = join(mobileRoot, "dist/ota");
await mkdir(outDir, { recursive: true });

let envelope: OtaEnvelope;
if (fromEnvelopePath) {
	const prior = (await Bun.file(fromEnvelopePath).json()) as OtaEnvelope;
	const expectedRuntimeVersion = readArg("--runtime-version") ?? process.env.FINGERPRINT;
	const sourceTag = readArg("--source-tag");
	envelope = republishManifestEnvelope(prior, privateKeyPem, certPem, {
		expectedRuntimeVersion,
		sourceTag,
	});
	console.log(
		`Republished OTA rollback: id=${envelope.id} runtimeVersion=${envelope.runtimeVersion} sourceTag=${envelope.sourceTag ?? "(none)"}`,
	);
} else {
	const runtimeVersion =
		readArg("--runtime-version") ??
		process.env.FINGERPRINT ??
		(await getAndroidFingerprint(mobileRoot));
	envelope = createRollbackDirectiveEnvelope(runtimeVersion, privateKeyPem, certPem);
	console.log(
		`Signed rollBackToEmbedded directive: id=${envelope.id} runtimeVersion=${envelope.runtimeVersion}`,
	);
}

await Bun.write(join(outDir, "envelope.json"), JSON.stringify(envelope));
