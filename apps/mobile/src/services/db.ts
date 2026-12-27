import { openDatabaseSync } from "expo-sqlite";

import { fold } from "@/lib/fold";
import type { FoundText } from "@/modules/rune-ink";
import type { LibraryItem } from "@/types/library";

/**
 * One JSON row per folder or document, so an edit only rewrites that document.
 * `page_index` is the search index, with a row per page for its printed text and one for each
 * handwriting language. It can always be read again, so older versions of it are dropped.
 */
const db = openDatabaseSync("library.db");
db.execSync(`
	PRAGMA journal_mode = WAL;
	CREATE TABLE IF NOT EXISTS items (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL);
	DROP TABLE IF EXISTS page_text;
	CREATE TABLE IF NOT EXISTS page_index (
		page_id TEXT NOT NULL, lang TEXT NOT NULL, stale INTEGER NOT NULL DEFAULT 0,
		lines TEXT NOT NULL, words TEXT NOT NULL, PRIMARY KEY (page_id, lang)
	);
`);

/** The `lang` of typed text, PDFs and pictures. */
export const PRINTED = "";

export const loadItems = (): Record<string, LibraryItem> =>
	Object.fromEntries(
		db
			.getAllSync<{ id: string; json: string }>("SELECT id, json FROM items")
			.map(({ id, json }) => [id, JSON.parse(json) as LibraryItem]),
	);

export const saveItems = (changed: LibraryItem[], removed: string[] = []) =>
	db.withTransactionSync(() => {
		for (const item of changed) {
			db.runSync(
				"INSERT OR REPLACE INTO items (id, json) VALUES (?, ?)",
				item.id,
				JSON.stringify(item),
			);
		}
		for (const id of removed) db.runSync("DELETE FROM items WHERE id = ?", id);
	});

export const savePageText = (pageId: string, lang: string, lines: FoundText[]) =>
	db.runAsync(
		"INSERT OR REPLACE INTO page_index (page_id, lang, stale, lines, words) VALUES (?, ?, 0, ?, ?)",
		pageId,
		lang,
		JSON.stringify(lines),
		fold(lines.flatMap((line) => [line.text, ...line.alternatives]).join("\n")),
	);

export const markPageStale = (pageId: string) =>
	db.runAsync("UPDATE page_index SET stale = 1 WHERE page_id = ?", pageId);

export const deletePageText = (pageIds: string[]) =>
	db.withTransactionSync(() => {
		for (const id of pageIds) db.runSync("DELETE FROM page_index WHERE page_id = ?", id);
	});

export const deleteLanguageText = (lang: string) =>
	db.runAsync("DELETE FROM page_index WHERE lang = ?", lang);

/** Pages whose text is up to date for this handwriting language, or for `PRINTED`. */
export const freshPageIds = (lang: string): Set<string> =>
	new Set(
		db
			.getAllSync<{ page_id: string }>(
				"SELECT page_id FROM page_index WHERE stale = 0 AND lang = ?",
				lang,
			)
			.map((row) => row.page_id),
	);

/** Every page whose text might contain the query. Callers do the exact match. */
export const searchPageText = async (query: string) => {
	const escaped = fold(query).replaceAll(/[\\%_]/gu, (c) => `\\${c}`);
	const rows = await db.getAllAsync<{ page_id: string; lines: string }>(
		String.raw`SELECT page_id, lines FROM page_index WHERE words LIKE ? ESCAPE '\' LIMIT 500`,
		`%${escaped}%`,
	);
	const pages = new Map<string, FoundText[]>();
	for (const { page_id, lines } of rows)
		pages.set(page_id, [
			...(pages.get(page_id) ?? []),
			...(JSON.parse(lines) as FoundText[]),
		]);
	return [...pages].map(([pageId, lines]) => ({ pageId, lines }));
};
