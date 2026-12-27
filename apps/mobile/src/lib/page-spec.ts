import type { PageSpec } from "@/modules/riha-ink";
import type { Page } from "@/types/library";

import { toArgb } from "./color";

/** The native side's view of a page. */
export const pageSpec = (page: Page): PageSpec => ({
	id: page.id,
	width: page.width,
	height: page.height,
	paper: page.paper,
	color: toArgb(page.color),
	file: page.file ?? null,
	filePage: page.filePage ?? -1,
});
