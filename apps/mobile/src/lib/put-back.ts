import type { Page } from "@/types/library";

import { splice } from "./arrays";

/**
 * Returns `pages` with deleted ones back where they were. `positions` are their old indexes, lowest
 * first. Pages the note already has are left out, as restoring a backup may have brought them back.
 */
export const putBack = (pages: Page[], deleted: Page[], positions: number[]) =>
	deleted.reduce(
		(all, page, i) =>
			all.some(({ id }) => id === page.id)
				? all
				: splice(all, Math.min(positions[i] ?? all.length, all.length), 0, page),
		pages,
	);
