import { AppState } from "react-native";
import { create } from "zustand";

import { type AutoUpdate, type Release, RihaInk } from "@/modules/riha-ink";
import { notify } from "@/stores/notice-store";
import { updateSettings, useSettingsStore } from "@/stores/settings-store";

import { backUpToDrive, hasNotes, logInAndBackUp, useDriveStore } from "./drive";

const CHECK_EVERY = 6 * 60 * 60 * 1000;

type Step = "backup" | "download" | "install";

interface UpdateState {
	/** Null when this is the newest version, or nobody checked yet. */
	release: Release | null;
	/** What "Update now" is doing. */
	step: Step | null;
	/** Part of the download that is done, from 0 to 1. */
	done: number;
	/** What the person wants to do without a backup. The dialog asks them to make one first. */
	asking: { goal: "update" | "automatic"; problem?: string } | null;
	/** Version whose banner was closed. */
	hidden: string | null;
}

export const useUpdateStore = create<UpdateState>()(() => ({
	release: null,
	step: null,
	done: 0,
	asking: null,
	hidden: null,
}));

let checkedAt = 0;

export const checkForUpdate = async () => {
	const release = await RihaInk.newerVersion();
	checkedAt = Date.now();
	useUpdateStore.setState({ release });
	return release;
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
	if (autoUpdate !== "never") await RihaInk.allowUpdates();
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
		await RihaInk.installUpdate();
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
	if (!useDriveStore.getState().email && !(await logInAndBackUp())) return;
	if (asking?.goal === "automatic") {
		await setMode("backedUp");
		notify("Updates now install by themselves");
	} else await updateNow();
};

/** Looks for updates while the app is open, and plans automatic ones. Returns a function that stops this. */
export const keepUpdated = () => {
	// A development build would replace itself with the released app.
	if (__DEV__) return () => undefined;
	const plan = () =>
		RihaInk.planUpdates(useSettingsStore.getState().autoUpdate).catch(() => undefined);
	const check = () => {
		if (Date.now() - checkedAt > CHECK_EVERY) checkForUpdate().catch(() => undefined);
	};
	void plan();
	check();
	const subscription = AppState.addEventListener("change", (state) => {
		if (state === "background") void plan();
		if (state === "active") check();
	});
	return () => subscription.remove();
};
