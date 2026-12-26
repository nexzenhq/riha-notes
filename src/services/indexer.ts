import { AppState } from "react-native";

import { pageSpec } from "@/lib/page-spec";
import { RuneInk } from "@/modules/rune-ink";
import { useLibraryStore } from "@/stores/library-store";
import { useSettingsStore } from "@/stores/settings-store";
import type { Page } from "@/types/library";

import { freshPageIds, markPageStale, savePageText } from "./db";

/**
 * Keeps the search index up to date in the background: one page at a time, and only once
 * writing has paused, so reading handwriting never competes with drawing it.
 */
const QUIET_MS = 2500;
/** A page is read whole every time, so while someone writes, wait for a real break. */
const WRITING_MS = 12_000;
let timer: ReturnType<typeof setTimeout> | undefined;
let running = false;
const listeners = new Set<() => void>();

const allPages = (): Page[] =>
	Object.values(useLibraryStore.getState().items).flatMap((item) =>
		item.kind === "document" ? item.pages : [],
	);

const run = async () => {
	if (running) return;
	running = true;
	try {
		const { language } = useSettingsStore.getState();
		const ready = await RuneInk.isLanguageReady(language).catch(() => false);
		const lang = ready ? language : "";
		const fresh = freshPageIds(lang);
		const next = allPages().find((page) => !fresh.has(page.id));
		if (next && AppState.currentState === "active") {
			// A page that cannot be read is stored as empty, or it would be retried forever.
			const lines = await RuneInk.readPage(pageSpec(next), language).catch(() => []);
			await savePageText(next.id, lang, lines);
			for (const listener of listeners) listener();
			schedule(30);
		}
	} finally {
		running = false;
	}
};

const schedule = (delay: number) => {
	clearTimeout(timer);
	timer = setTimeout(() => void run(), delay);
};

/** Call after a page was written on. */
export const pageEdited = (pageId: string) => {
	void markPageStale(pageId);
	schedule(WRITING_MS);
};

export const indexNewPages = () => schedule(QUIET_MS);

/** Runs `listener` whenever another page was read. Returns a function that stops it. */
export const onPageIndexed = (listener: () => void) => {
	listeners.add(listener);
	return () => {
		listeners.delete(listener);
	};
};

/** Call when a search begins, so it finds what was only just written. */
export const indexNow = () => schedule(0);

/** Fetches the handwriting model if needed, then reads everything written so far. */
export const prepareLanguage = async (language: string) => {
	if (!(await RuneInk.isLanguageReady(language)))
		await RuneInk.downloadLanguage(language);
	schedule(0);
};
