import { openDatabaseSync } from "expo-sqlite";

import type { FoundText } from "@/modules/rune-ink";
import type { LibraryItem } from "@/types/library";

/**
 * One JSON row per folder or document, so an edit only rewrites that document.
 * `page_text` is the search index; `lang` is empty until handwriting could be read.
 */
const db = openDatabaseSync("library.db");
db.execSync(`
	PRAGMA journal_mode = WAL;
	CREATE TABLE IF NOT EXISTS items (id TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL);
	CREATE TABLE IF NOT EXISTS page_text (
		page_id TEXT PRIMARY KEY NOT NULL, lang TEXT NOT NULL, stale INTEGER NOT NULL DEFAULT 0, lines TEXT NOT NULL
	);
`);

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
		"INSERT OR REPLACE INTO page_text (page_id, lang, stale, lines) VALUES (?, ?, 0, ?)",
		pageId,
		lang,
		JSON.stringify(lines),
	);

export const markPageStale = (pageId: string) =>
	db.runAsync("UPDATE page_text SET stale = 1 WHERE page_id = ?", pageId);

export const deletePageText = (pageIds: string[]) =>
	db.withTransactionSync(() => {
		for (const id of pageIds) db.runSync("DELETE FROM page_text WHERE page_id = ?", id);
	});

/** Pages whose text is up to date for this handwriting language. */
export const freshPageIds = (lang: string): Set<string> =>
	new Set(
		db
			.getAllSync<{ page_id: string }>(
				"SELECT page_id FROM page_text WHERE stale = 0 AND lang = ?",
				lang,
			)
			.map((row) => row.page_id),
	);

/** Every page whose text might contain the query. Callers do the exact match. */
export const searchPageText = async (query: string) => {
	const escaped = query.replaceAll(/[\\%_]/gu, (c) => `\\${c}`);
	const rows = await db.getAllAsync<{ page_id: string; lines: string }>(
		String.raw`SELECT page_id, lines FROM page_text WHERE lines LIKE ? ESCAPE '\' LIMIT 500`,
		`%${escaped}%`,
	);
	return rows.map((row) => ({
		pageId: row.page_id,
		lines: JSON.parse(row.lines) as FoundText[],
	}));
};
