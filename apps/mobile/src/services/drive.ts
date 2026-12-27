import { AppState } from "react-native";
import { create } from "zustand";

import { type DriveStatus, RuneInk } from "@/modules/rune-ink";
import { notify } from "@/stores/notice-store";

import { applyBackup, libraryJson } from "./files";

const WEEK = 7 * 24 * 60 * 60 * 1000;

/** Who is logged in and how the last backup went. Kotlin owns it, as backups also run without JS. */
export const useDriveStore = create<DriveStatus>()(() => ({
	email: null,
	lastAt: 0,
	problem: null,
}));

const refresh = async () => useDriveStore.setState(await RuneInk.driveStatus());

/** Hands the current library to the background job. Does nothing while logged out. */
const plan = async () => {
	await refresh();
	if (useDriveStore.getState().email) await RuneInk.planDriveBackup(libraryJson());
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

export const backUpToDrive = async () => {
	try {
		await RuneInk.planDriveBackup(libraryJson());
		await RuneInk.backUpToDrive();
	} finally {
		await refresh();
	}
};

/** False when the login was closed. */
export const connectDrive = async () => {
	const connected = await RuneInk.connectDrive();
	await refresh();
	return connected;
};

export const disconnectDrive = async () => {
	await RuneInk.disconnectDrive();
	await refresh();
};

export const restoreFromDrive = async (id: string) =>
	applyBackup(await RuneInk.restoreFromDrive(id));
