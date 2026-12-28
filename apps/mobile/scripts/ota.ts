import { createHash, createSign, createVerify, randomUUID } from "node:crypto";
import { basename, join } from "node:path";

export interface ExportAsset {
	path: string;
	ext: string;
}

export interface ExportMetadata {
	fileMetadata: {
		android?: {
			bundle: string;
			assets: ExportAsset[];
		};
	};
}

export interface ManifestAsset {
	hash: string;
	key: string;
	contentType: string;
	fileExtension?: string;
	url: string;
}

export interface ExpoUpdateManifest {
	id: string;
	createdAt: string;
	runtimeVersion: string;
	launchAsset: ManifestAsset;
	assets: ManifestAsset[];
	metadata: Record<string, string>;
	extra: Record<string, unknown>;
}

export interface ManifestEnvelope {
	kind?: "manifest";
	id: string;
	runtimeVersion: string;
	sourceTag?: string;
	manifest: string;
	signature: string;
}

export interface DirectiveEnvelope {
	kind: "directive";
	id: string;
	runtimeVersion: string;
	directive: string;
	signature: string;
}

export type OtaEnvelope = ManifestEnvelope | DirectiveEnvelope;

export interface StagedFile {
	sourcePath: string;
	uploadName: string;
	size: number;
}

const MIME_BY_EXT: Record<string, string> = {
	hbc: "application/javascript",
	js: "application/javascript",
	png: "image/png",
	jpg: "image/jpeg",
	jpeg: "image/jpeg",
	webp: "image/webp",
	gif: "image/gif",
	svg: "image/svg+xml",
	ttf: "font/ttf",
	otf: "font/otf",
	woff: "font/woff",
	woff2: "font/woff2",
	xml: "application/xml",
	json: "application/json",
};

const mimeFor = (ext: string) =>
	MIME_BY_EXT[ext.replace(/^\./, "").toLowerCase()] ?? "application/octet-stream";

/** Base64url SHA-256 without padding, matching Expo Updates' `UpdatesUtils.toBase64Url`. */
export const sha256Base64Url = (bytes: Uint8Array): string =>
	createHash("sha256").update(bytes).digest("base64url");

/** Signs raw manifest UTF-8 bytes and formats the RFC 8941 `expo-signature` header. */
export const signManifest = (
	manifestRaw: string,
	privateKeyPem: string,
	keyId = "main",
): string => {
	const sig = createSign("RSA-SHA256")
		.update(manifestRaw, "utf8")
		.sign(privateKeyPem, "base64");
	return `sig="${sig}", keyid="${keyId}", alg="rsa-v1_5-sha256"`;
};

/** Verifies an `expo-signature` header against the embedded X.509 certificate. */
export const verifyManifestSignature = (
	manifestRaw: string,
	signatureHeader: string,
	certificatePem: string,
): boolean => {
	const match = /sig="([^"]+)"/.exec(signatureHeader);
	if (!match?.[1]) return false;
	return createVerify("RSA-SHA256")
		.update(manifestRaw, "utf8")
		.verify(certificatePem, match[1], "base64");
};

export interface BuildManifestInput {
	exportDir: string;
	metadata: ExportMetadata;
	runtimeVersion: string;
	assetsBaseUrl: string;
	expoClient: Record<string, unknown>;
	createdAt?: string;
	id?: string;
}

/**
 * Turns `expo export --platform android` output into an Expo Updates v1 manifest
 * and a deduplicated list of flat upload files for GitHub Releases.
 */
export const buildManifestFromExport = async ({
	exportDir,
	metadata,
	runtimeVersion,
	assetsBaseUrl,
	expoClient,
	createdAt = new Date().toISOString(),
	id = randomUUID(),
}: BuildManifestInput): Promise<{
	manifest: ExpoUpdateManifest;
	files: StagedFile[];
}> => {
	const android = metadata.fileMetadata.android;
	if (!android) throw new Error("Export metadata does not contain an android build");

	const base = assetsBaseUrl.replace(/\/+$/, "");
	const files: StagedFile[] = [];
	const seenUploadNames = new Set<string>();

	const stageFile = (sourcePath: string, uploadName: string, size: number) => {
		if (seenUploadNames.has(uploadName)) return;
		seenUploadNames.add(uploadName);
		files.push({ sourcePath, uploadName, size });
	};

	const bundlePath = join(exportDir, android.bundle);
	const bundleBytes = new Uint8Array(await Bun.file(bundlePath).arrayBuffer());
	const bundleHash = sha256Base64Url(bundleBytes);
	const bundleKey = createHash("sha256").update(bundleBytes).digest("hex").slice(0, 32);
	const bundleExt = android.bundle.endsWith(".hbc") ? ".hbc" : ".js";
	const bundleUploadName = `bundle-${bundleKey}${bundleExt}`;
	stageFile(bundlePath, bundleUploadName, bundleBytes.byteLength);

	const launchAsset: ManifestAsset = {
		hash: bundleHash,
		key: bundleKey,
		contentType: "application/javascript",
		fileExtension: bundleExt,
		url: `${base}/${bundleUploadName}`,
	};

	const assets: ManifestAsset[] = [];
	for (const asset of android.assets) {
		const sourcePath = join(exportDir, asset.path);
		const bytes = new Uint8Array(await Bun.file(sourcePath).arrayBuffer());
		const key = basename(asset.path);
		if (!/^[a-zA-Z0-9._-]+$/.test(key)) {
			throw new Error(`Unsafe asset key in export metadata: ${key}`);
		}
		const cleanExt = asset.ext.replace(/^\./, "");
		const uploadName = `asset-${key}.${cleanExt}`;
		stageFile(sourcePath, uploadName, bytes.byteLength);
		assets.push({
			hash: sha256Base64Url(bytes),
			key,
			contentType: mimeFor(cleanExt),
			fileExtension: `.${cleanExt}`,
			url: `${base}/${uploadName}`,
		});
	}

	const manifest: ExpoUpdateManifest = {
		id,
		createdAt,
		runtimeVersion,
		launchAsset,
		assets,
		metadata: {},
		extra: { expoClient },
	};

	return { manifest, files };
};

/** Serializes, signs, verifies, and wraps a manifest in the GitHub Release envelope. */
export const createSignedEnvelope = (
	manifest: ExpoUpdateManifest,
	privateKeyPem: string,
	certificatePem: string,
	sourceTag?: string,
): ManifestEnvelope => {
	const manifestRaw = JSON.stringify(manifest);
	const signature = signManifest(manifestRaw, privateKeyPem);
	if (!verifyManifestSignature(manifestRaw, signature, certificatePem)) {
		throw new Error(
			"Signed manifest failed verification against apps/mobile/certs/certificate.pem",
		);
	}
	return {
		kind: "manifest",
		id: manifest.id,
		runtimeVersion: manifest.runtimeVersion,
		...(sourceTag ? { sourceTag } : {}),
		manifest: manifestRaw,
		signature,
	};
};

/** Signs a `rollBackToEmbedded` directive so devices immediately revert to the APK's built-in JS bundle. */
export const createRollbackDirectiveEnvelope = (
	runtimeVersion: string,
	privateKeyPem: string,
	certificatePem: string,
	commitTime = new Date().toISOString(),
	id = randomUUID(),
): DirectiveEnvelope => {
	const directiveRaw = JSON.stringify({
		type: "rollBackToEmbedded",
		parameters: { commitTime },
	});
	const signature = signManifest(directiveRaw, privateKeyPem);
	if (!verifyManifestSignature(directiveRaw, signature, certificatePem)) {
		throw new Error(
			"Signed rollback directive failed verification against apps/mobile/certs/certificate.pem",
		);
	}
	return {
		kind: "directive",
		id,
		runtimeVersion,
		directive: directiveRaw,
		signature,
	};
};

export interface RepublishOptions {
	expectedRuntimeVersion?: string;
	sourceTag?: string;
	createdAt?: string;
	id?: string;
}

/**
 * Re-timestamps and re-signs a previously published OTA envelope so devices running a newer broken
 * update accept the older assets immediately without rebuilding or re-uploading.
 */
export const republishManifestEnvelope = (
	prior: OtaEnvelope,
	privateKeyPem: string,
	certificatePem: string,
	options: RepublishOptions = {},
): ManifestEnvelope => {
	if (prior.kind === "directive") {
		throw new Error("Cannot republish a directive envelope as a manifest");
	}
	const manifest = JSON.parse(prior.manifest) as ExpoUpdateManifest;
	if (manifest.runtimeVersion !== prior.runtimeVersion) {
		throw new Error(
			`Envelope runtimeVersion (${prior.runtimeVersion}) does not match manifest (${manifest.runtimeVersion})`,
		);
	}
	if (
		options.expectedRuntimeVersion &&
		prior.runtimeVersion !== options.expectedRuntimeVersion
	) {
		throw new Error(
			`Target envelope runtimeVersion (${prior.runtimeVersion}) does not match channel (${options.expectedRuntimeVersion})`,
		);
	}
	const createdAt = options.createdAt ?? new Date().toISOString();
	const id = options.id ?? randomUUID();
	return createSignedEnvelope(
		{ ...manifest, id, createdAt },
		privateKeyPem,
		certificatePem,
		options.sourceTag ?? prior.sourceTag,
	);
};

export interface TaggedEnvelope {
	tag: string;
	envelope: OtaEnvelope;
}

/**
 * Picks the release tag immediately older than the currently active OTA on a channel.
 * Throws if the channel is already rolled back to the embedded bundle or cannot be matched to a known release,
 * so a repeated `previous` rollback never re-publishes a broken newer update.
 */
export const pickPreviousOtaTag = (
	releasesNewestFirst: TaggedEnvelope[],
	current: OtaEnvelope | null,
	runtimeVersion: string,
): string | null => {
	if (!current) return null;
	if (current.kind === "directive") {
		throw new Error(
			"Channel is already rolled back to the embedded APK bundle. Use target=tag to pick a specific release.",
		);
	}
	const matching = releasesNewestFirst.filter(
		(release) =>
			release.envelope.kind !== "directive" &&
			release.envelope.runtimeVersion === runtimeVersion,
	);
	const activeIndex = matching.findIndex((release) =>
		current.sourceTag
			? release.tag === current.sourceTag
			: release.envelope.id === current.id,
	);
	if (activeIndex < 0) {
		throw new Error(
			"Could not match the active OTA channel envelope to a release tag. Use target=tag or target=embedded.",
		);
	}
	return matching[activeIndex + 1]?.tag ?? null;
};
