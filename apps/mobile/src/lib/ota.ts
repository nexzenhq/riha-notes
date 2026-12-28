export const OTA_CHECK_INTERVAL_MS = 48 * 60 * 60 * 1000;

export interface OtaClient {
	isEnabled: boolean;
	checkForUpdateAsync: () => Promise<{
		isAvailable: boolean;
		isRollBackToEmbedded?: boolean;
	}>;
	fetchUpdateAsync: () => Promise<{
		isNew: boolean;
		isRollBackToEmbedded?: boolean;
	}>;
	reloadAsync: () => Promise<void>;
}

export interface OtaDeferral {
	readonly isDeferred: boolean;
	acquire: () => () => void;
}

/** Tracks operations (an open note, file picker, or login) that must not be interrupted by a background reload. */
export const createOtaDeferral = (): OtaDeferral => {
	let count = 0;
	return {
		get isDeferred() {
			return count > 0;
		},
		acquire() {
			count += 1;
			let released = false;
			return () => {
				if (released) return;
				released = true;
				count = Math.max(0, count - 1);
			};
		},
	};
};

export const appOtaDeferral = createOtaDeferral();

/** Prevents an automatic background JS reload until the returned release callback runs. */
export const deferOtaReload = () => appOtaDeferral.acquire();

/** Runs an async task (such as a system picker or login) without letting an OTA reload interrupt it. */
export const withOtaDeferred = async <T>(task: () => Promise<T>): Promise<T> => {
	const release = deferOtaReload();
	try {
		return await task();
	} finally {
		release();
	}
};

/** True when enough time has passed since the last successful OTA check and no update is already waiting. */
export const shouldCheckOta = (
	lastCheckedAt: number | null,
	now: number,
	otaReady: boolean,
) => {
	if (otaReady) return false;
	if (lastCheckedAt === null) return true;
	// Allow a check if the device clock moved backward rather than stalling updates.
	if (now < lastCheckedAt) return true;
	return now - lastCheckedAt >= OTA_CHECK_INTERVAL_MS;
};

export interface FetchOtaOptions {
	onChecked?: () => Promise<void>;
	beforeFetch?: () => Promise<void>;
}

/** Checks for a matching JS update or rollback directive and downloads it quietly. */
export const fetchOtaIfAvailable = async (
	client: OtaClient,
	alreadyReady: boolean,
	options: FetchOtaOptions = {},
): Promise<boolean> => {
	if (!client.isEnabled) return false;
	if (alreadyReady) return true;
	const check = await client.checkForUpdateAsync();
	await options.onChecked?.();
	if (!check.isAvailable && !check.isRollBackToEmbedded) return false;
	await options.beforeFetch?.();
	const fetched = await client.fetchUpdateAsync();
	return fetched.isNew || Boolean(fetched.isRollBackToEmbedded);
};

/** Flushes pending ink to disk, then reloads into the downloaded JS update. */
export const flushAndReloadOta = async (
	client: Pick<OtaClient, "reloadAsync">,
	flushPages: () => Promise<void>,
) => {
	await flushPages();
	await client.reloadAsync();
};
