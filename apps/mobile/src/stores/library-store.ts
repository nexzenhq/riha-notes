import { randomUUID } from "expo-crypto";
import { create } from "zustand";

import { splice } from "@/lib/arrays";
import { isLive } from "@/lib/library-view";
import { DEFAULT_PAPER, pageFromPaper } from "@/lib/papers";
import { putBack } from "@/lib/put-back";
import { deletePageText, loadItems, saveItems } from "@/services/db";
import { type PagePosition, RihaInk } from "@/modules/riha-ink";
import type { Folder, LibraryItem, NoteDocument, Page } from "@/types/library";

export type NewPage = Omit<Page, "id" | "bookmarked"> & { bookmarked?: boolean };

interface LibraryState {
	items: Record<string, LibraryItem>;
}

/** The whole library in memory, mirrored to SQLite by every action below. */
export const useLibraryStore = create<LibraryState>()(() => ({ items: loadItems() }));

const get = () => useLibraryStore.getState().items;

/** The single write path: database first, then memory, so the UI never shows unsaved state. */
const commit = (changed: LibraryItem[], removed: string[] = []) => {
	saveItems(changed, removed);
	const items = { ...get() };
	for (const item of changed) items[item.id] = item;
	for (const id of removed) delete items[id];
	useLibraryStore.setState({ items });
};

export const getDocument = (id: string): NoteDocument | undefined => {
	const item = get()[id];
	return item?.kind === "document" ? item : undefined;
};

const withIds = (pages: NewPage[]): Page[] =>
	pages.map((page) => ({ bookmarked: false, ...page, id: randomUUID() }));

const base = (title: string, parentId: string | null) => {
	const now = Date.now();
	return {
		id: randomUUID(),
		title,
		parentId,
		createdAt: now,
		updatedAt: now,
		starred: false,
		trashedAt: null,
	};
};

export const createFolder = (title: string, parentId: string | null, color: string) => {
	const folder: Folder = { ...base(title, parentId), kind: "folder", color };
	commit([folder]);
	return folder;
};

export const createDocument = (
	title: string,
	parentId: string | null,
	pages: NewPage[],
	lastPage = 0,
) => {
	const document: NoteDocument = {
		...base(title, parentId),
		kind: "document",
		pages: withIds(pages),
		lastPage,
	};
	commit([document]);
	return document;
};

export const createQuickNote = (parentId: string | null) => {
	const stamp = new Date().toLocaleString(undefined, {
		day: "numeric",
		month: "short",
		hour: "2-digit",
		minute: "2-digit",
	});
	return createDocument(`Quick note, ${stamp}`, parentId, [
		pageFromPaper({ ...DEFAULT_PAPER, paper: "dotted" }),
	]);
};

const patch = (id: string, change: Partial<Folder> | Partial<NoteDocument>) => {
	const item = get()[id];
	if (item) commit([{ ...item, ...change } as LibraryItem]);
};

export const renameItem = (id: string, title: string) =>
	patch(id, { title: title.trim() });
export const recolorFolder = (id: string, color: string) => patch(id, { color });
export const toggleStar = (id: string) => patch(id, { starred: !get()[id]?.starred });
/** Pages go by while scrolling, so the spot on the page is unknown until `setLastPosition`. */
export const setLastPage = (id: string, lastPage: number) => {
	if (getDocument(id)?.lastPage !== lastPage)
		patch(id, { lastPage, lastPosition: undefined });
};
export const setLastPosition = (id: string, lastPage: number, next: PagePosition) => {
	const document = getDocument(id);
	const last = document?.lastPosition;
	const same = last?.x === next.x && last.y === next.y && last.zoom === next.zoom;
	if (document?.lastPage !== lastPage || !same)
		patch(id, { lastPage, lastPosition: next });
};

/** Bumps the modified date, at most once every few seconds while writing. */
export const touchDocument = (id: string) => {
	const item = get()[id];
	if (item && Date.now() - item.updatedAt > 5000) patch(id, { updatedAt: Date.now() });
};

/** An item plus everything nested inside it. */
const withDescendants = (id: string): LibraryItem[] => {
	const items = get();
	const root = items[id];
	if (!root) return [];
	const children = Object.values(items).filter((item) => item.parentId === id);
	return [root, ...children.flatMap((child) => withDescendants(child.id))];
};

/** Moves items, skipping any folder that would end up inside itself. */
export const moveItems = (ids: string[], parentId: string | null) => {
	const items = get();
	commit(
		ids.flatMap((id) => {
			const item = items[id];
			const intoItself =
				parentId !== null && withDescendants(id).some((inner) => inner.id === parentId);
			return item && !intoItself ? [{ ...item, parentId }] : [];
		}),
	);
};

export const trashItems = (ids: string[]) => {
	const now = Date.now();
	commit(ids.flatMap((id) => (get()[id] ? [{ ...get()[id]!, trashedAt: now }] : [])));
};

/** Takes an item out of the trash. Deleted pages go back into their note while it is still there. */
export const restoreItem = (id: string) => {
	const items = get();
	const item = items[id];
	if (!item) return;
	if (item.kind === "document" && item.deletedFrom) {
		const { deletedFrom, ...pagesOnly } = item;
		const source = getDocument(deletedFrom.id);
		if (source && isLive(items, source)) {
			const pages = putBack(source.pages, item.pages, deletedFrom.positions);
			// The note then opens on what was just brought back.
			const lastPage = pages.findIndex((page) => page.id === item.pages[0]?.id);
			commit(
				[{ ...source, pages, lastPage, lastPosition: undefined, updatedAt: Date.now() }],
				[id],
			);
			return;
		}
		commit([pagesOnly]);
		restoreItem(id);
		return;
	}
	// Its folder may be gone or still in the trash; bring it back to the top level then.
	const parent = item.parentId ? items[item.parentId] : undefined;
	const parentId = parent && parent.trashedAt === null ? item.parentId : null;
	commit([{ ...item, trashedAt: null, parentId }]);
};

const filesOf = (items: LibraryItem[]) =>
	new Set(
		items.flatMap((item) =>
			item.kind === "document" ? item.pages.flatMap((page) => page.file ?? []) : [],
		),
	);

/** Removes pages' ink, search text and any PDF or picture no other page uses. */
const purge = (doomed: string[], maybeUnused: Set<string>) => {
	const items = Object.values(get());
	const used = filesOf(items);
	// A restored backup can bring a page back while a deleted copy is still in the trash.
	const kept = new Set(
		items.flatMap((item) =>
			item.kind === "document" ? item.pages.map((page) => page.id) : [],
		),
	);
	const pageIds = doomed.filter((id) => !kept.has(id));
	void RihaInk.deletePages(pageIds);
	void RihaInk.deleteAssets([...maybeUnused].filter((file) => !used.has(file)));
	deletePageText(pageIds);
};

export const deleteForever = (ids: string[]) => {
	const doomed = ids.flatMap(withDescendants);
	commit(
		[],
		doomed.map((item) => item.id),
	);
	purge(
		doomed.flatMap((item) =>
			item.kind === "document" ? item.pages.map((page) => page.id) : [],
		),
		filesOf(doomed),
	);
};

const copyPages = async (pages: Page[]) => {
	const copies = withIds(pages);
	await RihaInk.copyPages(pages.map((page, i) => [page.id, copies[i]!.id]));
	return copies;
};

export const duplicateItem = async (id: string): Promise<void> => {
	const parents = new Map<string, string>();
	const copies: LibraryItem[] = [];
	for (const item of withDescendants(id).filter((inner) => inner.trashedAt === null)) {
		const isRoot = item.id === id;
		const copy = {
			...item,
			...base(isRoot ? `${item.title} copy` : item.title, item.parentId),
			parentId: isRoot ? item.parentId : (parents.get(item.parentId ?? "") ?? null),
		};
		parents.set(item.id, copy.id);
		copies.push(
			copy.kind === "document" ? { ...copy, pages: await copyPages(copy.pages) } : copy,
		);
	}
	commit(copies);
};

// Pages

export const insertPages = (documentId: string, at: number, pages: NewPage[]) => {
	const document = getDocument(documentId);
	if (!document) return;
	const next = splice(document.pages, at, 0, ...withIds(pages));
	patch(documentId, { pages: next, updatedAt: Date.now() });
};

export const updatePages = (documentId: string, ids: string[], change: Partial<Page>) => {
	const document = getDocument(documentId);
	if (!document) return;
	const pages = document.pages.map((page) =>
		ids.includes(page.id) ? { ...page, ...change } : page,
	);
	patch(documentId, { pages });
};

/** Copies pages and puts each copy right after the last original. */
export const duplicatePages = async (documentId: string, ids: string[]) => {
	const document = getDocument(documentId);
	if (!document) return;
	const originals = document.pages.filter((page) => ids.includes(page.id));
	const copies = await copyPages(originals);
	const at = document.pages.findLastIndex((page) => ids.includes(page.id)) + 1;
	patch(documentId, {
		pages: splice(document.pages, at, 0, ...copies),
		updatedAt: Date.now(),
	});
};

/**
 * Moves pages to the trash as a note of their own. A document always keeps at least one page, so
 * without any left it gets blank paper.
 */
export const deletePages = (documentId: string, ids: string[]) => {
	const document = getDocument(documentId);
	if (!document) return;
	const positions = document.pages.flatMap((page, i) =>
		ids.includes(page.id) ? [i] : [],
	);
	const [first] = positions;
	if (first === undefined) return;
	const kept = document.pages.filter((page) => !ids.includes(page.id));
	const pages = kept.length > 0 ? kept : withIds([pageFromPaper(DEFAULT_PAPER)]);
	const name = positions.length === 1 ? `Page ${first + 1}` : `${positions.length} pages`;
	const now = Date.now();
	commit([
		{
			...document,
			pages,
			lastPage: Math.min(document.lastPage, pages.length - 1),
			updatedAt: now,
		},
		{
			...base(`${name} of ${document.title}`, document.parentId),
			kind: "document",
			pages: positions.flatMap((i) => document.pages[i] ?? []),
			lastPage: 0,
			trashedAt: now,
			deletedFrom: { id: documentId, positions },
		},
	]);
};

export const movePage = (documentId: string, from: number, to: number) => {
	const document = getDocument(documentId);
	const page = document?.pages[from];
	if (!document || !page || to < 0 || to >= document.pages.length) return;
	patch(documentId, { pages: splice(splice(document.pages, from, 1), to, 0, page) });
};

/** Adds everything from a backup. Items with the same id are replaced by the backup's copy. */
export const mergeBackup = (json: string) => {
	const backup = JSON.parse(json) as { items: LibraryItem[] };
	commit(backup.items);
	deletePageText(
		backup.items.flatMap((item) =>
			item.kind === "document" ? item.pages.map((page) => page.id) : [],
		),
	);
};
