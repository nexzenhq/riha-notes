import Storage from "expo-sqlite/kv-store";
import { create } from "zustand";
import { createJSONStorage, persist } from "zustand/middleware";

import { DEFAULT_PAPER, type PaperChoice } from "@/lib/papers";

/** What one finger does on the page. `auto` draws until a stylus is used, then scrolls. */
export type FingerMode = "auto" | "draw" | "scroll";

interface Settings {
	vertical: boolean;
	fingerMode: FingerMode;
	stylusSeen: boolean;
	/** BCP-47 tag of the handwriting model. */
	language: string;
	sort: "date" | "name" | "type";
	layout: "grid" | "list";
	lastPaper: PaperChoice;
	recentSearches: string[];
	openTabs: string[];
}

export const useSettingsStore = create<Settings>()(
	persist(
		(): Settings => ({
			vertical: true,
			fingerMode: "auto",
			stylusSeen: false,
			language: "en-US",
			sort: "date",
			layout: "grid",
			lastPaper: DEFAULT_PAPER,
			recentSearches: [],
			openTabs: [],
		}),
		{ name: "settings", storage: createJSONStorage(() => Storage) },
	),
);

export const updateSettings = (change: Partial<Settings>) =>
	useSettingsStore.setState(change);

const MAX_TABS = 8;

export const openTab = (id: string) => {
	const { openTabs } = useSettingsStore.getState();
	if (!openTabs.includes(id))
		updateSettings({ openTabs: [...openTabs, id].slice(-MAX_TABS) });
};

export const closeTab = (id: string) =>
	updateSettings({
		openTabs: useSettingsStore.getState().openTabs.filter((tab) => tab !== id),
	});

export const rememberSearch = (query: string) => {
	const text = query.trim();
	if (!text) return;
	const others = useSettingsStore.getState().recentSearches.filter((q) => q !== text);
	updateSettings({ recentSearches: [text, ...others].slice(0, 8) });
};
