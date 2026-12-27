import { AppState } from "react-native";

import { pageSpec } from "@/lib/page-spec";
import { RihaInk } from "@/modules/riha-ink";
import { useLibraryStore } from "@/stores/library-store";
import { updateSettings, useSettingsStore } from "@/stores/settings-store";
import type { Page } from "@/types/library";

import {
	deleteLanguageText,
	freshPageIds,
	markPageStale,
	PRINTED,
	savePageText,
} from "./db";

/**
 * Keeps the search index up to date in the background: one page at a time, and only once
 * writing has paused, so reading handwriting never competes with drawing it.
 *
 * Handwriting is read once per chosen language. All pages are read in one language before the
 * next, so only one language model is in memory and it is not reloaded for every page.
 */
const QUIET_MS = 2500;
/** A page is read whole every time, so while someone writes, wait for a real break. */
const WRITING_MS = 12_000;
/** Lets the app breathe between pages. */
const PAUSE_MS = 30;
let timer: ReturnType<typeof setTimeout> | undefined;
let quietUntil = 0;
let running = false;
/** Something asked for a run while one was going. */
let again = false;
/** Pages written on since their reading began. */
const edited = new Set<string>();
const listeners = new Set<() => void>();

const allPages = (): Page[] =>
	Object.values(useLibraryStore.getState().items).flatMap((item) =>
		item.kind === "document" ? item.pages : [],
	);

/** Everything still to read, grouped by language. */
const unread = async () => {
	const pages = allPages();
	const { languages } = useSettingsStore.getState();
	const ready = await Promise.all(
		languages.map((tag) => RihaInk.isLanguageReady(tag).catch(() => false)),
	);
	return [PRINTED, ...languages.filter((_, index) => ready[index])].flatMap((lang) => {
		const fresh = freshPageIds(lang);
		return pages.filter((page) => !fresh.has(page.id)).map((page) => ({ page, lang }));
	});
};

const run = async () => {
	if (running) {
		again = true;
		return;
	}
	running = true;
	again = false;
	try {
		for (const { page, lang } of await unread()) {
			if (again || Date.now() < quietUntil || AppState.currentState !== "active") break;
			edited.delete(page.id);
			// A page that cannot be read is stored as empty, or it would be retried forever.
			const lines = await (
				lang === PRINTED
					? RihaInk.readPrinted(pageSpec(page))
					: RihaInk.readHandwriting(page.id, lang)
			).catch(() => []);
			// The page or the choice of languages may have changed while it was read.
			const wanted = [PRINTED, ...useSettingsStore.getState().languages].includes(lang);
			if (edited.has(page.id) || !wanted) continue;
			await savePageText(page.id, lang, lines);
			for (const listener of listeners) listener();
			await new Promise((resolve) => setTimeout(resolve, PAUSE_MS));
		}
	} finally {
		running = false;
		if (again) schedule(PAUSE_MS);
	}
};

const schedule = (delay: number) => {
	clearTimeout(timer);
	timer = setTimeout(() => void run(), Math.max(delay, quietUntil - Date.now()));
};

/** Call after a page was written on. */
export const pageEdited = (pageId: string) => {
	edited.add(pageId);
	void markPageStale(pageId);
	quietUntil = Date.now() + WRITING_MS;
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
export const indexNow = () => {
	quietUntil = 0;
	schedule(0);
};

const download = async (tag: string) => {
	if (!(await RihaInk.isLanguageReady(tag))) await RihaInk.downloadLanguage(tag);
};

/** Fetches missing handwriting models, then reads everything written so far. */
export const prepareLanguages = async () => {
	try {
		await Promise.all(useSettingsStore.getState().languages.map(download));
	} finally {
		schedule(0);
	}
};

/** Needs internet the first time. Only the new language is read, the others are kept. */
export const addLanguage = async (tag: string) => {
	await download(tag);
	updateSettings({ languages: [...useSettingsStore.getState().languages, tag] });
	schedule(0);
};

export const removeLanguage = async (tag: string) => {
	updateSettings({
		languages: useSettingsStore.getState().languages.filter((other) => other !== tag),
	});
	// Stops a run that may still be reading this language.
	schedule(0);
	await deleteLanguageText(tag);
};
