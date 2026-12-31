import type { PagePosition } from "@/modules/riha-ink";

export interface Page {
	id: string;
	/** Points (1/72 inch). */
	width: number;
	height: number;
	/** A template id, or `cover-<artwork>`. */
	paper: string;
	/** Paper colour, `#rrggbb`. */
	color: string;
	/** PDF or picture shown under the ink, by file name in app storage. */
	file?: string;
	/** Page inside the PDF. Missing when `file` is a picture. */
	filePage?: number;
	bookmarked: boolean;
	/** Set when the page is listed in the document's outline. */
	outline?: string;
}

interface ItemBase {
	id: string;
	/** Containing folder, or null at the top level. */
	parentId: string | null;
	title: string;
	createdAt: number;
	updatedAt: number;
	starred: boolean;
	/** When it was moved to the trash, or null. */
	trashedAt: number | null;
}

export interface Folder extends ItemBase {
	kind: "folder";
	color: string;
}

export interface NoteDocument extends ItemBase {
	kind: "document";
	pages: Page[];
	/** Where reading stopped, to reopen there. */
	lastPage: number;
	/** The exact spot on `lastPage`. Notes from before this was kept open at the top of the page. */
	lastPosition?: PagePosition;
	/** Set on deleted pages, which wait in the trash as a note of their own. */
	deletedFrom?: { id: string; positions: number[] };
}

export type LibraryItem = Folder | NoteDocument;
