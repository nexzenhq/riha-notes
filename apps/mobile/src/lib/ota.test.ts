import { describe, expect, test } from "bun:test";

import {
	createOtaDeferral,
	fetchOtaIfAvailable,
	flushAndReloadOta,
	OTA_CHECK_INTERVAL_MS,
	type OtaClient,
	shouldCheckOta,
} from "./ota";

const makeClient = (overrides: Partial<OtaClient> = {}): OtaClient => ({
	isEnabled: true,
	checkForUpdateAsync: async () => ({ isAvailable: false }),
	fetchUpdateAsync: async () => ({ isNew: false }),
	reloadAsync: async () => undefined,
	...overrides,
});

describe("createOtaDeferral", () => {
	test("stays deferred until every holder releases, ignoring duplicate releases", () => {
		const deferral = createOtaDeferral();
		expect(deferral.isDeferred).toBe(false);

		const releaseA = deferral.acquire();
		const releaseB = deferral.acquire();
		expect(deferral.isDeferred).toBe(true);

		releaseA();
		releaseA();
		expect(deferral.isDeferred).toBe(true);

		releaseB();
		expect(deferral.isDeferred).toBe(false);
	});
});

describe("shouldCheckOta", () => {
	test("checks on first run, then waits 48 hours unless an update is already ready", () => {
		const start = 1_000_000_000;
		expect(shouldCheckOta(null, start, false)).toBe(true);
		expect(shouldCheckOta(null, start, true)).toBe(false);
		expect(shouldCheckOta(start, start + OTA_CHECK_INTERVAL_MS - 1, false)).toBe(false);
		expect(shouldCheckOta(start, start + OTA_CHECK_INTERVAL_MS, false)).toBe(true);
		expect(shouldCheckOta(start, start + OTA_CHECK_INTERVAL_MS, true)).toBe(false);
		expect(shouldCheckOta(start, start - 1000, false)).toBe(true);
	});
});

describe("fetchOtaIfAvailable", () => {
	test("skips when updates are disabled", async () => {
		let checked = false;
		const ready = await fetchOtaIfAvailable(
			makeClient({
				isEnabled: false,
				checkForUpdateAsync: async () => {
					checked = true;
					return { isAvailable: true };
				},
			}),
			false,
		);
		expect(ready).toBe(false);
		expect(checked).toBe(false);
	});

	test("fetches when available and returns true on a new bundle", async () => {
		const calls: string[] = [];
		const ready = await fetchOtaIfAvailable(
			makeClient({
				checkForUpdateAsync: async () => {
					calls.push("check");
					return { isAvailable: true };
				},
				fetchUpdateAsync: async () => {
					calls.push("fetch");
					return { isNew: true };
				},
			}),
			false,
		);
		expect(ready).toBe(true);
		expect(calls).toEqual(["check", "fetch"]);
	});

	test("fetches when server sends a rollBackToEmbedded directive", async () => {
		const calls: string[] = [];
		const ready = await fetchOtaIfAvailable(
			makeClient({
				checkForUpdateAsync: async () => {
					calls.push("check");
					return { isAvailable: false, isRollBackToEmbedded: true };
				},
				fetchUpdateAsync: async () => {
					calls.push("fetch");
					return { isNew: false, isRollBackToEmbedded: true };
				},
			}),
			false,
		);
		expect(ready).toBe(true);
		expect(calls).toEqual(["check", "fetch"]);
	});

	test("returns true immediately when already downloaded", async () => {
		let checked = false;
		const ready = await fetchOtaIfAvailable(
			makeClient({
				checkForUpdateAsync: async () => {
					checked = true;
					return { isAvailable: false };
				},
			}),
			true,
		);
		expect(ready).toBe(true);
		expect(checked).toBe(false);
	});

	test("records check time even if beforeFetch fails, stops before downloading, and skips beforeFetch when up to date", async () => {
		let fetched = false;
		let checkedRecorded = 0;
		await expect(
			fetchOtaIfAvailable(
				makeClient({
					checkForUpdateAsync: async () => ({ isAvailable: true }),
					fetchUpdateAsync: async () => {
						fetched = true;
						return { isNew: true };
					},
				}),
				false,
				{
					onChecked: async () => {
						checkedRecorded += 1;
					},
					beforeFetch: async () => {
						throw new Error("Drive backup failed");
					},
				},
			),
		).rejects.toThrow("Drive backup failed");
		expect(fetched).toBe(false);
		expect(checkedRecorded).toBe(1);

		let beforeFetchCalled = false;
		const ready = await fetchOtaIfAvailable(
			makeClient({ checkForUpdateAsync: async () => ({ isAvailable: false }) }),
			false,
			{
				onChecked: async () => {
					checkedRecorded += 1;
				},
				beforeFetch: async () => {
					beforeFetchCalled = true;
				},
			},
		);
		expect(ready).toBe(false);
		expect(beforeFetchCalled).toBe(false);
		expect(checkedRecorded).toBe(2);
	});
});

describe("flushAndReloadOta", () => {
	test("flushes pages to disk before reloading", async () => {
		const order: string[] = [];
		await flushAndReloadOta(
			{
				reloadAsync: async () => {
					order.push("reload");
				},
			},
			async () => {
				order.push("flush");
			},
		);
		expect(order).toEqual(["flush", "reload"]);
	});
});
