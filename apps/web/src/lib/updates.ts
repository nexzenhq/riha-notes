const DEFAULT_RELEASES_BASE = "https://github.com/nexzenhq/riha-notes/releases/download";

const RUNTIME_VERSION_RE = /^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$/;

const BASE_HEADERS = {
	"expo-protocol-version": "1",
	"expo-sfv-version": "0",
	"cache-control": "private, max-age=0",
};

interface ManifestEnvelope {
	kind?: "manifest";
	id: string;
	runtimeVersion: string;
	manifest: string;
	signature: string;
}

interface DirectiveEnvelope {
	kind: "directive";
	id: string;
	runtimeVersion: string;
	directive: string;
	signature: string;
}

type OtaEnvelope = ManifestEnvelope | DirectiveEnvelope;

const isNonEmptyString = (value: unknown): value is string =>
	typeof value === "string" && value.length > 0;

const isEnvelope = (value: unknown): value is OtaEnvelope => {
	if (typeof value !== "object" || value === null) return false;
	const obj = value as Record<string, unknown>;
	if (
		!isNonEmptyString(obj.id) ||
		!isNonEmptyString(obj.runtimeVersion) ||
		!isNonEmptyString(obj.signature)
	) {
		return false;
	}
	if (obj.kind === "directive") return isNonEmptyString(obj.directive);
	return (
		(obj.kind === undefined || obj.kind === "manifest") && isNonEmptyString(obj.manifest)
	);
};

/** Parses the RFC 8941 string list in `Expo-Recent-Failed-Update-IDs`. */
const parseFailedIds = (header: string | null): Set<string> => {
	const ids = new Set<string>();
	if (!header) return ids;
	for (const match of header.matchAll(/"([^"]+)"/g)) {
		const id = match[1];
		if (id) ids.add(id.toLowerCase());
	}
	return ids;
};

const noUpdate = () => new Response(null, { status: 204, headers: BASE_HEADERS });

/** Formats a signed directive as an Expo Updates v1 `multipart/mixed` response. */
const directiveResponse = (directiveRaw: string, signature: string) => {
	const boundary = "riha-ota-directive";
	const body = [
		`--${boundary}`,
		'Content-Disposition: form-data; name="directive"',
		"Content-Type: application/json; charset=utf-8",
		`expo-signature: ${signature}`,
		"",
		directiveRaw,
		`--${boundary}--`,
		"",
	].join("\r\n");

	return new Response(body, {
		status: 200,
		headers: {
			...BASE_HEADERS,
			"content-type": `multipart/mixed; boundary=${boundary}`,
		},
	});
};

export interface UpdateHandlerOptions {
	releasesBaseUrl?: string;
	fetcher?: typeof fetch;
}

/**
 * Serves Expo Updates protocol v1 responses by forwarding pre-signed manifests
 * or rollback directives from GitHub Releases (`ota-rv-<runtimeVersion>/envelope.json`).
 *
 * The signing private key stays in GitHub Actions; this endpoint only adds the
 * protocol headers that GitHub Releases cannot send directly.
 */
export const handleUpdateRequest = async (
	request: Request,
	options: UpdateHandlerOptions = {},
): Promise<Response> => {
	const protocol = request.headers.get("expo-protocol-version");
	if (protocol !== null && protocol !== "1") {
		return new Response("Unsupported expo-protocol-version", { status: 400 });
	}

	const platform = request.headers.get("expo-platform");
	if (!platform) {
		return new Response("Missing expo-platform header", { status: 400 });
	}
	if (platform !== "android") return noUpdate();

	const runtimeVersion = request.headers.get("expo-runtime-version")?.trim();
	if (
		!runtimeVersion ||
		runtimeVersion.includes("..") ||
		!RUNTIME_VERSION_RE.test(runtimeVersion)
	) {
		return new Response("Missing or invalid expo-runtime-version header", {
			status: 400,
		});
	}

	const releasesBase = (options.releasesBaseUrl ?? DEFAULT_RELEASES_BASE).replace(
		/\/+$/,
		"",
	);
	const fetcher = options.fetcher ?? fetch;
	const envelopeUrl = `${releasesBase}/ota-rv-${encodeURIComponent(runtimeVersion)}/envelope.json`;

	let upstream: Response;
	try {
		upstream = await fetcher(envelopeUrl, {
			redirect: "follow",
			signal: AbortSignal.timeout(10_000),
		});
	} catch {
		return new Response("Could not reach update storage", { status: 502 });
	}

	if (upstream.status === 404) return noUpdate();
	if (!upstream.ok) {
		return new Response("Upstream update storage error", { status: 502 });
	}

	let parsed: unknown;
	try {
		parsed = await upstream.json();
	} catch {
		return new Response("Malformed update envelope", { status: 502 });
	}

	if (!isEnvelope(parsed) || parsed.runtimeVersion !== runtimeVersion) {
		return new Response("Invalid update envelope", { status: 502 });
	}

	const currentId = request.headers.get("expo-current-update-id")?.trim().toLowerCase();

	if (parsed.kind === "directive") {
		const embeddedId = request.headers
			.get("expo-embedded-update-id")
			?.trim()
			.toLowerCase();
		if (currentId && embeddedId && currentId === embeddedId) return noUpdate();
		return directiveResponse(parsed.directive, parsed.signature);
	}

	if (currentId && currentId === parsed.id.toLowerCase()) return noUpdate();

	const failedIds = parseFailedIds(request.headers.get("expo-recent-failed-update-ids"));
	if (failedIds.has(parsed.id.toLowerCase())) return noUpdate();

	return new Response(parsed.manifest, {
		status: 200,
		headers: {
			...BASE_HEADERS,
			"content-type": "application/expo+json; charset=utf-8",
			"expo-signature": parsed.signature,
		},
	});
};
