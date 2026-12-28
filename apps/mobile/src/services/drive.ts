import { AppState } from "react-native";
import { create } from "zustand";

import { withOtaDeferred } from "@/lib/ota";
import { type DriveStatus, RihaInk } from "@/modules/riha-ink";
import { useLibraryStore } from "@/stores/library-store";
import { notify } from "@/stores/notice-store";

import { applyBackup, libraryJson } from "./files";

const WEEK = 7 * 24 * 60 * 60 * 1000;

/** Who is logged in and how the last backup went. Kotlin owns it, as backups also run without JS. */
export const useDriveStore = create<DriveStatus>()(() => ({
	email: null,
	lastAt: 0,
	problem: null,
}));

const refresh = async () => useDriveStore.setState(await RihaInk.driveStatus());

/** Hands the current library to the background job. Does nothing while logged out. */
const plan = async () => {
	await refresh();
	if (useDriveStore.getState().email) await RihaInk.planDriveBackup(libraryJson());
};

/** Plans a backup at start and each time the app is put away. Returns a function that stops this. */
export const keepDriveBackedUp = () => {
	const start = async () => {
		await plan();
		const { email, lastAt, problem } = useDriveStore.getState();
		if (!email) return;
		if (problem) notify(`Google Drive backup stopped. ${problem}.`);
		else if (lastAt > 0 && Date.now() - lastAt > WEEK)
			notify("No Google Drive backup for over a week. Connect to Wi-Fi.");
	};
	start().catch(() => undefined);
	const subscription = AppState.addEventListener("change", (state) => {
		if (state === "background") plan().catch(() => undefined);
		if (state === "active") refresh().catch(() => undefined);
	});
	return () => subscription.remove();
};

export const hasNotes = () =>
	Object.values(useLibraryStore.getState().items).some(
		(item) => item.kind === "document",
	);

export const backUpToDrive = async () => {
	if (!hasNotes()) throw new Error("There are no notes to back up yet");
	try {
		await RihaInk.planDriveBackup(libraryJson());
		await RihaInk.backUpToDrive();
	} finally {
		await refresh();
	}
};

/** False when the login was closed. */
export const logInAndBackUp = async () => {
	const connected = await withOtaDeferred(() => RihaInk.connectDrive());
	await refresh();
	if (!connected) return false;
	if (!hasNotes()) {
		notify("Logged in. You can restore an earlier backup in Settings.");
		return true;
	}
	notify("Logged in. Backing up now.");
	await backUpToDrive();
	notify("Backed up to Google Drive");
	return true;
};

export const disconnectDrive = async () => {
	await RihaInk.disconnectDrive();
	await refresh();
};

export const restoreFromDrive = async (id: string) =>
	applyBackup(await RihaInk.restoreFromDrive(id));
