import type { Page } from "@/types/library";

import { PAPER_COLORS } from "./design-tokens";

/** Template ids match the `when` in modules/riha-ink Paper.kt. */
export const PAPERS = [
	{ id: "blank", label: "Blank" },
	{ id: "dotted", label: "Dotted" },
	{ id: "squared", label: "Squared" },
	{ id: "squared-large", label: "Large squares" },
	{ id: "ruled", label: "Ruled" },
	{ id: "ruled-wide", label: "Wide ruled" },
	{ id: "ruled-margin", label: "Ruled, margin" },
	{ id: "cornell", label: "Cornell" },
	{ id: "two-column", label: "Two columns" },
	{ id: "checklist", label: "Checklist" },
	{ id: "daily", label: "Day planner" },
	{ id: "weekly", label: "Week planner" },
	{ id: "monthly", label: "Month planner" },
	{ id: "music", label: "Music" },
] as const;

export type PaperId = (typeof PAPERS)[number]["id"];
export type PaperColor = keyof typeof PAPER_COLORS;

/** Cover artwork ids, drawn natively in any colour. */
export const COVERS = [
	"stitch",
	"hills",
	"petals",
	"terrazzo",
	"arches",
	"bands",
] as const;
export type CoverId = (typeof COVERS)[number];

/** Width and height in points, portrait. */
export const PAPER_SIZES = {
	Screen: [612, 816],
	A4: [595, 842],
	A5: [420, 595],
	Letter: [612, 792],
	Square: [612, 612],
} as const;
export type PaperSize = keyof typeof PAPER_SIZES;

export interface PaperChoice {
	paper: PaperId;
	color: PaperColor;
	size: PaperSize;
	landscape: boolean;
}

export const DEFAULT_PAPER: PaperChoice = {
	paper: "ruled",
	color: "white",
	size: "Screen",
	landscape: false,
};

type PageLook = Omit<Page, "id" | "bookmarked">;

export const pageFromPaper = ({
	paper,
	color,
	size,
	landscape,
}: PaperChoice): PageLook => {
	const [short, long] = PAPER_SIZES[size];
	return {
		width: landscape ? long : short,
		height: landscape ? short : long,
		paper,
		color: PAPER_COLORS[color],
	};
};

export const pageFromCover = (
	cover: CoverId,
	color: string,
	choice: PaperChoice,
): PageLook => ({
	...pageFromPaper(choice),
	paper: `cover-${cover}`,
	color,
});
