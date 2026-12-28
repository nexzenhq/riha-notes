import Storage from "expo-sqlite/kv-store";
import * as Updates from "expo-updates";
import { AppState } from "react-native";
import { create } from "zustand";

import {
	appOtaDeferral,
	fetchOtaIfAvailable,
	flushAndReloadOta,
	shouldCheckOta,
	withOtaDeferred,
} from "@/lib/ota";
import { type AutoUpdate, type Release, RihaInk } from "@/modules/riha-ink";
import { notify } from "@/stores/notice-store";
import { updateSettings, useSettingsStore } from "@/stores/settings-store";

import {
	backUpToDrive,
	hasNotes,
	logInAndBackUp,
	refreshDriveStatus,
	useDriveStore,
} from "./drive";

const CHECK_EVERY = 6 * 60 * 60 * 1000;
const OTA_LAST_CHECKED_KEY = "ota.lastCheckedAt";

type Step = "backup" | "download" | "install";

interface UpdateState {
	/** Null when this is the newest version, or nobody checked yet. */
	release: Release | null;
	/** What "Update now" is doing. */
	step: Step | null;
	/** Part of the download that is done, from 0 to 1. */
	done: number;
	/** What the person wants to do without a backup. The dialog asks them to make one first. */
	asking: { goal: "update" | "ota" | "automatic"; problem?: string } | null;
	/** Version whose banner was closed. */
	hidden: string | null;
	/** True once a signed JS update is downloaded and waiting to apply. */
	otaReady: boolean;
}

export const useUpdateStore = create<UpdateState>()(() => ({
	release: null,
	step: null,
	done: 0,
	asking: null,
	hidden: null,
	otaReady: false,
}));

let checkedAt = 0;
let otaLastCheckedAt: number | null | undefined;
let otaInFlight: Promise<boolean> | null = null;
let reloadingOta = false;

const getOtaLastCheckedAt = async (): Promise<number | null> => {
	if (otaLastCheckedAt !== undefined) return otaLastCheckedAt;
	try {
		const raw = await Storage.getItem(OTA_LAST_CHECKED_KEY);
		const parsed = raw ? Number(raw) : Number.NaN;
		otaLastCheckedAt = Number.isFinite(parsed) && parsed > 0 ? parsed : null;
	} catch {
		otaLastCheckedAt = null;
	}
	return otaLastCheckedAt;
};

const recordOtaChecked = async (at = Date.now()) => {
	otaLastCheckedAt = at;
	await Storage.setItem(OTA_LAST_CHECKED_KEY, String(at)).catch(() => undefined);
};

const checkForApkUpdate = async () => {
	const release = await RihaInk.newerVersion();
	checkedAt = Date.now();
	useUpdateStore.setState({ release });
	return release;
};

const waitForSettingsHydration = () =>
	useSettingsStore.persist.hasHydrated()
		? Promise.resolve()
		: new Promise<void>((resolve) => {
				const unsub = useSettingsStore.persist.onFinishHydration(() => {
					unsub();
					resolve();
				});
			});

const isAutoUpdateEnabled = () => {
	const mode = useSettingsStore.getState().autoUpdate;
	return (
		mode === "always" || (mode === "backedUp" && useDriveStore.getState().email !== null)
	);
};

const backUpBeforeAutomaticOta = async () => {
	if (useSettingsStore.getState().autoUpdate !== "backedUp") return;
	if (!useDriveStore.getState().email) {
		throw new Error("Google Drive backup is required before automatic updates");
	}
	if (hasNotes()) await backUpToDrive();
};

const checkForOtaUpdate = async (beforeFetch?: () => Promise<void>): Promise<boolean> => {
	if (__DEV__ || !Updates.isEnabled) return false;
	if (useUpdateStore.getState().otaReady) return true;
	if (otaInFlight) return otaInFlight;
	const task = fetchOtaIfAvailable(Updates, useUpdateStore.getState().otaReady, {
		onChecked: () => recordOtaChecked(),
		beforeFetch,
	})
		.then((ready) => {
			if (ready) useUpdateStore.setState({ otaReady: true });
			return ready;
		})
		.finally(() => {
			if (otaInFlight === task) otaInFlight = null;
		});
	otaInFlight = task;
	return task;
};

const downloadOta = async (): Promise<boolean> => {
	if (__DEV__ || !Updates.isEnabled) return false;
	if (useUpdateStore.getState().otaReady) return true;
	if (otaInFlight) return otaInFlight;
	const task = Updates.fetchUpdateAsync()
		.then((fetched) => {
			const ready = fetched.isNew || Boolean(fetched.isRollBackToEmbedded);
			if (ready) useUpdateStore.setState({ otaReady: true });
			return ready;
		})
		.finally(() => {
			if (otaInFlight === task) otaInFlight = null;
		});
	otaInFlight = task;
	return task;
};

const installOtaWithBackupPrompt = async (): Promise<"ota" | "prompt" | "none"> => {
	if (useUpdateStore.getState().otaReady) return "ota";
	await waitForSettingsHydration();
	if (hasNotes() && useSettingsStore.getState().autoUpdate !== "always") {
		if (!useDriveStore.getState().email) {
			await refreshDriveStatus().catch(() => undefined);
		}
		if (!useDriveStore.getState().email) {
			useUpdateStore.setState({ asking: { goal: "ota" } });
			return "prompt";
		}
		try {
			await backUpToDrive();
		} catch (error) {
			const problem = error instanceof Error ? error.message : "Something went wrong";
			useUpdateStore.setState({ asking: { goal: "ota", problem } });
			return "prompt";
		}
	}
	return (await downloadOta()) ? "ota" : "none";
};

const checkOtaAvailability = async (): Promise<boolean> => {
	if (__DEV__ || !Updates.isEnabled) return false;
	if (useUpdateStore.getState().otaReady) return true;
	if (otaInFlight) {
		await otaInFlight.catch(() => false);
		if (useUpdateStore.getState().otaReady) return true;
	}
	const check = await Updates.checkForUpdateAsync();
	await recordOtaChecked();
	return check.isAvailable || Boolean(check.isRollBackToEmbedded);
};

const checkOtaIfDue = async (isStopped?: () => boolean) => {
	if (otaInFlight) return;
	await Promise.all([waitForSettingsHydration(), refreshDriveStatus()]);
	if (isStopped?.() || !isAutoUpdateEnabled()) return;
	const lastCheckedAt = await getOtaLastCheckedAt();
	if (
		isStopped?.() ||
		!shouldCheckOta(lastCheckedAt, Date.now(), useUpdateStore.getState().otaReady)
	) {
		return;
	}
	await checkForOtaUpdate(backUpBeforeAutomaticOta);
};

/** Checks for both a full APK release and a smaller JS update. APK takes precedence. */
export const checkForUpdate = async (): Promise<"apk" | "ota" | "prompt" | "none"> => {
	const [apk, ota] = await Promise.allSettled([
		checkForApkUpdate(),
		checkOtaAvailability(),
	]);
	if (apk.status === "fulfilled" && apk.value) return "apk";
	if (ota.status === "fulfilled" && ota.value) return installOtaWithBackupPrompt();
	if (apk.status === "rejected") throw apk.reason;
	if (ota.status === "rejected") throw ota.reason;
	return "none";
};

/** Flushes pending ink edits and reloads into the downloaded JS update. */
export const applyOtaUpdate = async () => {
	if (reloadingOta || __DEV__ || !Updates.isEnabled) return;
	reloadingOta = true;
	try {
		await flushAndReloadOta(Updates, () => RihaInk.flushPages());
	} catch (error) {
		reloadingOta = false;
		throw error;
	}
};

/** True when updates install by themselves, which by default needs the Google Drive backup. */
export const useAutoUpdates = () => {
	const mode = useSettingsStore((state) => state.autoUpdate);
	const drive = useDriveStore((state) => state.email !== null);
	return mode === "always" || (mode === "backedUp" && drive);
};

const setMode = async (autoUpdate: AutoUpdate) => {
	updateSettings({ autoUpdate });
	await RihaInk.planUpdates(autoUpdate);
	if (autoUpdate !== "never") await withOtaDeferred(() => RihaInk.allowUpdates());
};

export const setAutoUpdates = async (on: boolean) => {
	if (!on) await setMode("never");
	else if (useDriveStore.getState().email) await setMode("backedUp");
	else useUpdateStore.setState({ asking: { goal: "automatic" } });
};

const install = async () => {
	useUpdateStore.setState({ step: "download", done: 0 });
	const progress = RihaInk.addListener("onUpdateProgress", ({ done }) =>
		useUpdateStore.setState({ done, step: done < 1 ? "download" : "install" }),
	);
	try {
		await withOtaDeferred(() => RihaInk.installUpdate());
	} finally {
		progress.remove();
	}
};

/** Backs up, then downloads and installs the update. Asks first when there can be no backup. */
export const updateNow = async () => {
	if (useUpdateStore.getState().step) return;
	if (!useDriveStore.getState().email) {
		useUpdateStore.setState({ asking: { goal: "update" } });
		return;
	}
	try {
		if (hasNotes()) {
			useUpdateStore.setState({ step: "backup" });
			try {
				await backUpToDrive();
			} catch (error) {
				const problem = error instanceof Error ? error.message : "Something went wrong";
				useUpdateStore.setState({ asking: { goal: "update", problem } });
				return;
			}
		}
		await install();
	} finally {
		useUpdateStore.setState({ step: null });
	}
};

export const cancelAsking = () => useUpdateStore.setState({ asking: null });

/** Goes on with what the person wanted, although there is no backup. */
export const continueWithoutBackup = async () => {
	const goal = useUpdateStore.getState().asking?.goal;
	cancelAsking();
	if (goal === "automatic") return setMode("always");
	if (goal === "ota") {
		if (await downloadOta()) notify("A small update is ready. Tap to restart.");
		return;
	}
	try {
		await install();
	} finally {
		useUpdateStore.setState({ step: null });
	}
};

/** Logs in to Google Drive or tries the backup again, then goes on with what the person wanted. */
export const backUpFirst = async () => {
	const { asking } = useUpdateStore.getState();
	cancelAsking();
	const wasLoggedIn = useDriveStore.getState().email !== null;
	if (!wasLoggedIn && !(await logInAndBackUp())) return;
	if (asking?.goal === "automatic") {
		await setMode("backedUp");
		notify("Updates now install by themselves");
	} else if (asking?.goal === "ota") {
		const ready = wasLoggedIn
			? (await installOtaWithBackupPrompt()) === "ota"
			: await downloadOta();
		if (ready) notify("A small update is ready. Tap to restart.");
	} else await updateNow();
};

/** Looks for updates while the app is open, and plans automatic ones. Returns a function that stops this. */
export const keepUpdated = () => {
	// A development build would replace itself with the released app.
	if (__DEV__) return () => undefined;
	let stopped = false;
	const plan = async () => {
		await waitForSettingsHydration();
		if (stopped) return;
		await RihaInk.planUpdates(useSettingsStore.getState().autoUpdate);
	};
	const checkApk = () => {
		if (Date.now() - checkedAt > CHECK_EVERY) checkForApkUpdate().catch(() => undefined);
	};
	const checkOta = () => {
		checkOtaIfDue(() => stopped).catch(() => undefined);
	};
	void plan().catch(() => undefined);
	checkApk();
	checkOta();
	const subscription = AppState.addEventListener("change", (state) => {
		if (state === "background") {
			void plan().catch(() => undefined);
			if (
				useSettingsStore.persist.hasHydrated() &&
				isAutoUpdateEnabled() &&
				useUpdateStore.getState().otaReady &&
				!appOtaDeferral.isDeferred &&
				!useUpdateStore.getState().step
			) {
				void applyOtaUpdate().catch(() => undefined);
			}
			return;
		}
		if (state !== "active") return;
		checkApk();
		checkOta();
	});
	return () => {
		stopped = true;
		subscription.remove();
	};
};
