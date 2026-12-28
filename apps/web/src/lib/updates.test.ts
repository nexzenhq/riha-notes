import { describe, expect, test } from "bun:test";

import { handleUpdateRequest } from "./updates";

const RUNTIME = "6e41ba8e44e77510a7e555f1e26d2615785395d3";
const UPDATE_ID = "11111111-2222-4333-8444-555555555555";
const MANIFEST_RAW = JSON.stringify({
	id: UPDATE_ID,
	createdAt: "2026-12-27T12:00:00.000Z",
	runtimeVersion: RUNTIME,
	launchAsset: {
		hash: "abc",
		key: "bundle",
		contentType: "application/javascript",
		url: "https://example.com/bundle.hbc",
	},
	assets: [],
	metadata: {},
	extra: {},
});
const SIGNATURE = 'sig="dGVzdA==", keyid="main", alg="rsa-v1_5-sha256"';

const makeRequest = (headers: Record<string, string>) =>
	new Request("https://rihanotes.nexzen.sh/api/updates", { headers });

const mockFetcher = (handler: (url: string) => Response): typeof fetch =>
	(async (input) => handler(String(input))) as typeof fetch;

describe("handleUpdateRequest", () => {
	test("returns pre-signed manifest verbatim with Expo protocol v1 headers", async () => {
		let fetchedUrl = "";
		const res = await handleUpdateRequest(
			makeRequest({
				"expo-protocol-version": "1",
				"expo-platform": "android",
				"expo-runtime-version": RUNTIME,
			}),
			{
				releasesBaseUrl: "https://example.test/releases/download",
				fetcher: mockFetcher((url) => {
					fetchedUrl = url;
					return Response.json({
						id: UPDATE_ID,
						runtimeVersion: RUNTIME,
						manifest: MANIFEST_RAW,
						signature: SIGNATURE,
					});
				}),
			},
		);

		expect(fetchedUrl).toBe(
			`https://example.test/releases/download/ota-rv-${RUNTIME}/envelope.json`,
		);
		expect(res.status).toBe(200);
		expect(res.headers.get("expo-protocol-version")).toBe("1");
		expect(res.headers.get("expo-sfv-version")).toBe("0");
		expect(res.headers.get("expo-signature")).toBe(SIGNATURE);
		expect(res.headers.get("content-type")).toBe("application/expo+json; charset=utf-8");
		expect(await res.text()).toBe(MANIFEST_RAW);
	});

	test("returns 204 when no OTA exists for the runtime version", async () => {
		const res = await handleUpdateRequest(
			makeRequest({
				"expo-protocol-version": "1",
				"expo-platform": "android",
				"expo-runtime-version": RUNTIME,
			}),
			{ fetcher: mockFetcher(() => new Response(null, { status: 404 })) },
		);

		expect(res.status).toBe(204);
		expect(res.headers.get("expo-protocol-version")).toBe("1");
	});

	test("returns 204 when client already runs the published update", async () => {
		const res = await handleUpdateRequest(
			makeRequest({
				"expo-protocol-version": "1",
				"expo-platform": "android",
				"expo-runtime-version": RUNTIME,
				"expo-current-update-id": UPDATE_ID.toUpperCase(),
			}),
			{
				fetcher: mockFetcher(() =>
					Response.json({
						id: UPDATE_ID,
						runtimeVersion: RUNTIME,
						manifest: MANIFEST_RAW,
						signature: SIGNATURE,
					}),
				),
			},
		);

		expect(res.status).toBe(204);
	});

	test("returns 204 when published update recently failed to launch on the device", async () => {
		const res = await handleUpdateRequest(
			makeRequest({
				"expo-protocol-version": "1",
				"expo-platform": "android",
				"expo-runtime-version": RUNTIME,
				"expo-recent-failed-update-ids": `"${UPDATE_ID}"`,
			}),
			{
				fetcher: mockFetcher(() =>
					Response.json({
						id: UPDATE_ID,
						runtimeVersion: RUNTIME,
						manifest: MANIFEST_RAW,
						signature: SIGNATURE,
					}),
				),
			},
		);

		expect(res.status).toBe(204);
	});

	test("rejects invalid runtime versions and unsupported protocol versions", async () => {
		const traversal = await handleUpdateRequest(
			makeRequest({
				"expo-protocol-version": "1",
				"expo-platform": "android",
				"expo-runtime-version": "../secret",
			}),
		);
		expect(traversal.status).toBe(400);

		const oldProto = await handleUpdateRequest(
			makeRequest({
				"expo-protocol-version": "0",
				"expo-platform": "android",
				"expo-runtime-version": RUNTIME,
			}),
		);
		expect(oldProto.status).toBe(400);
	});

	test("serves a signed rollBackToEmbedded directive as multipart/mixed", async () => {
		const directiveRaw = JSON.stringify({
			type: "rollBackToEmbedded",
			parameters: { commitTime: "2026-12-28T01:00:00.000Z" },
		});
		const res = await handleUpdateRequest(
			makeRequest({
				"expo-protocol-version": "1",
				"expo-platform": "android",
				"expo-runtime-version": RUNTIME,
				"expo-current-update-id": UPDATE_ID,
				"expo-embedded-update-id": "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee",
			}),
			{
				fetcher: mockFetcher(() =>
					Response.json({
						kind: "directive",
						id: "rollback-1",
						runtimeVersion: RUNTIME,
						directive: directiveRaw,
						signature: SIGNATURE,
					}),
				),
			},
		);

		expect(res.status).toBe(200);
		expect(res.headers.get("content-type")).toContain("multipart/mixed; boundary=");
		expect(res.headers.get("expo-protocol-version")).toBe("1");
		const text = await res.text();
		expect(text).toContain('Content-Disposition: form-data; name="directive"');
		expect(text).toContain(`expo-signature: ${SIGNATURE}`);
		expect(text).toContain(directiveRaw);
	});

	test("returns 204 for rollBackToEmbedded when client is already on embedded bundle", async () => {
		const embeddedId = "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee";
		const res = await handleUpdateRequest(
			makeRequest({
				"expo-protocol-version": "1",
				"expo-platform": "android",
				"expo-runtime-version": RUNTIME,
				"expo-current-update-id": embeddedId,
				"expo-embedded-update-id": embeddedId,
			}),
			{
				fetcher: mockFetcher(() =>
					Response.json({
						kind: "directive",
						id: "rollback-1",
						runtimeVersion: RUNTIME,
						directive: JSON.stringify({
							type: "rollBackToEmbedded",
							parameters: { commitTime: "2026-12-28T01:00:00.000Z" },
						}),
						signature: SIGNATURE,
					}),
				),
			},
		);

		expect(res.status).toBe(204);
	});

	test("returns 502 if upstream envelope runtimeVersion mismatches request", async () => {
		const res = await handleUpdateRequest(
			makeRequest({
				"expo-protocol-version": "1",
				"expo-platform": "android",
				"expo-runtime-version": RUNTIME,
			}),
			{
				fetcher: mockFetcher(() =>
					Response.json({
						id: UPDATE_ID,
						runtimeVersion: "different-fingerprint",
						manifest: MANIFEST_RAW,
						signature: SIGNATURE,
					}),
				),
			},
		);
		expect(res.status).toBe(502);
	});
});
