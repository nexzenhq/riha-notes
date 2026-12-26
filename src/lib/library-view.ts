import type { LibraryItem } from "@/types/library";

export type SortOrder = "date" | "name" | "type";

const byName = (a: LibraryItem, b: LibraryItem) =>
	a.title.localeCompare(b.title, undefined, { numeric: true, sensitivity: "base" });

export const sortItems = (items: LibraryItem[], order: SortOrder) =>
	[...items].sort((a, b) => {
		if (order === "date") return b.updatedAt - a.updatedAt;
		if (order === "type" && a.kind !== b.kind) return a.kind === "folder" ? -1 : 1;
		return byName(a, b);
	});

/** Items directly inside a folder (null is the top level), without trash. */
export const childrenOf = (items: Record<string, LibraryItem>, parentId: string | null) =>
	Object.values(items).filter(
		(item) => item.parentId === parentId && item.trashedAt === null,
	);

/** False for items in the trash or inside a trashed folder. */
export const isLive = (
	items: Record<string, LibraryItem>,
	item: LibraryItem,
): boolean => {
	if (item.trashedAt !== null) return false;
	const parent = item.parentId ? items[item.parentId] : undefined;
	return parent ? isLive(items, parent) : true;
};

export const itemDetail = (item: LibraryItem, items: Record<string, LibraryItem>) => {
	if (item.kind === "folder") {
		const count = childrenOf(items, item.id).length;
		return count === 1 ? "1 item" : `${count} items`;
	}
	return new Date(item.updatedAt).toLocaleDateString(undefined, {
		day: "numeric",
		month: "short",
		year: "numeric",
	});
};
