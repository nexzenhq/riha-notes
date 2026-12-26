import type { NoteDocument, Page } from "@/types/library";

import { DEFAULT_PAPER, pageFromPaper } from "./papers";

const isWritable = (page: Page) => !page.file && !page.paper.startsWith("cover-");

/**
 * Paper for a page added next to `index`: the same as there, or the closest ordinary page
 * when that one is a cover, PDF or picture.
 */
export const nextPage = ({ pages }: NoteDocument, index: number) => {
	const model =
		pages.slice(0, index + 1).findLast(isWritable) ?? pages.slice(index).find(isWritable);
	const here = pages[index];
	if (!model) {
		// Nothing but PDF or pictures: blank paper in the same size keeps the document even.
		const blank = { ...pageFromPaper(DEFAULT_PAPER), paper: "blank" };
		return here ? { ...blank, width: here.width, height: here.height } : blank;
	}
	const { width, height, paper, color } = model;
	return { width, height, paper, color };
};
