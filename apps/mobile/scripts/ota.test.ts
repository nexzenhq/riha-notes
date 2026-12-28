import { generateKeyPairSync } from "node:crypto";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { describe, expect, test } from "bun:test";

import {
	buildManifestFromExport,
	createRollbackDirectiveEnvelope,
	createSignedEnvelope,
	republishManifestEnvelope,
	sha256Base64Url,
	signManifest,
	verifyManifestSignature,
} from "./ota.ts";

const mobileRoot = join(import.meta.dir, "..");
const repoRoot = join(mobileRoot, "../..");

describe("OTA manifest builder and signer", () => {
	test("builds protocol v1 manifest with base64url hashes and flat upload names", async () => {
		const dir = mkdtempSync(join(tmpdir(), "riha-ota-test-"));
		try {
			const bundleContent = new TextEncoder().encode("hermes-bytecode-fixture");
			const fontContent = new TextEncoder().encode("font-bytes");
			await Bun.write(join(dir, "_expo/static/js/android/entry-123.hbc"), bundleContent);
			await Bun.write(join(dir, "assets/ddbb1cd55ad509e82377bd10beed6506"), fontContent);

			const { manifest, files } = await buildManifestFromExport({
				exportDir: dir,
				metadata: {
					fileMetadata: {
						android: {
							bundle: "_expo/static/js/android/entry-123.hbc",
							assets: [{ path: "assets/ddbb1cd55ad509e82377bd10beed6506", ext: "ttf" }],
						},
					},
				},
				runtimeVersion: "abc123fingerprint",
				assetsBaseUrl:
					"https://github.com/nexzenhq/riha-notes/releases/download/ota-test/",
				expoClient: { name: "Riha Notes", version: "1.2.0" },
				id: "11111111-2222-4333-8444-555555555555",
				createdAt: "2026-12-27T12:00:00.000Z",
			});

			expect(manifest.id).toBe("11111111-2222-4333-8444-555555555555");
			expect(manifest.runtimeVersion).toBe("abc123fingerprint");
			expect(manifest.launchAsset.hash).toBe(sha256Base64Url(bundleContent));
			expect(manifest.launchAsset.hash).not.toContain("=");
			expect(manifest.launchAsset.contentType).toBe("application/javascript");
			expect(manifest.launchAsset.url).toMatch(
				/^https:\/\/github\.com\/nexzenhq\/riha-notes\/releases\/download\/ota-test\/bundle-[a-f0-9]+\.hbc$/,
			);
			expect(manifest.assets).toEqual([
				{
					hash: sha256Base64Url(fontContent),
					key: "ddbb1cd55ad509e82377bd10beed6506",
					contentType: "font/ttf",
					fileExtension: ".ttf",
					url: "https://github.com/nexzenhq/riha-notes/releases/download/ota-test/asset-ddbb1cd55ad509e82377bd10beed6506.ttf",
				},
			]);
			expect(manifest.extra).toEqual({
				expoClient: { name: "Riha Notes", version: "1.2.0" },
			});
			expect(files).toHaveLength(2);
		} finally {
			rmSync(dir, { recursive: true, force: true });
		}
	});

	test("signs with RSA-SHA256 in Expo SFV format and detects tampering", () => {
		const { privateKey, publicKey } = generateKeyPairSync("rsa", {
			modulusLength: 2048,
			publicKeyEncoding: { type: "spki", format: "pem" },
			privateKeyEncoding: { type: "pkcs8", format: "pem" },
		});
		const body = '{"id":"test"}';
		const header = signManifest(body, privateKey);

		expect(header).toMatch(
			/^sig="[A-Za-z0-9+/=]+", keyid="main", alg="rsa-v1_5-sha256"$/,
		);
		expect(verifyManifestSignature(body, header, publicKey)).toBe(true);
		expect(verifyManifestSignature('{"id":"tampered"}', header, publicKey)).toBe(false);
	});

	test("repo certificate verifies envelopes signed with local private key when present", async () => {
		const keyFile = Bun.file(join(repoRoot, ".keys/ota/private-key.pem"));
		if (!(await keyFile.exists())) return;
		const certPem = await Bun.file(join(mobileRoot, "certs/certificate.pem")).text();
		const keyPem = await keyFile.text();
		const envelope = createSignedEnvelope(
			{
				id: "11111111-2222-4333-8444-555555555555",
				createdAt: "2026-12-27T12:00:00.000Z",
				runtimeVersion: "test-rv",
				launchAsset: {
					hash: "abc",
					key: "bundle",
					contentType: "application/javascript",
					url: "https://example.test/bundle.hbc",
				},
				assets: [],
				metadata: {},
				extra: {},
			},
			keyPem,
			certPem,
		);
		expect(verifyManifestSignature(envelope.manifest, envelope.signature, certPem)).toBe(
			true,
		);

		const rollback = createRollbackDirectiveEnvelope("test-rv", keyPem, certPem);
		expect(rollback.kind).toBe("directive");
		expect(verifyManifestSignature(rollback.directive, rollback.signature, certPem)).toBe(
			true,
		);
		expect(JSON.parse(rollback.directive).type).toBe("rollBackToEmbedded");

		const republished = republishManifestEnvelope(
			envelope,
			keyPem,
			certPem,
			"2026-12-28T02:00:00.000Z",
		);
		expect(republished.id).not.toBe(envelope.id);
		expect(JSON.parse(republished.manifest).createdAt).toBe("2026-12-28T02:00:00.000Z");
		expect(
			verifyManifestSignature(republished.manifest, republished.signature, certPem),
		).toBe(true);
	});
});
