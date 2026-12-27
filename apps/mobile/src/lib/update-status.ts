import type { Release } from "@/modules/riha-ink";

/** One line about an update, before and while it installs. */
export const updateStatus = (
	{ size }: Release,
	step: "backup" | "download" | "install" | null,
	done: number,
) => {
	if (step === "backup") return "Backing up to Google Drive first";
	if (step === "download") return `Downloading, ${Math.round(done * 100)}%`;
	if (step === "install") return "Installing. The app closes when it is done.";
	return `${Math.round(size / 1e6)} MB. The app closes to update, then you can open it again.`;
};
