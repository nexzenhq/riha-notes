import type { FoundText, Highlight } from "@/modules/riha-ink";

import { fold } from "./fold";

/** Share of the line before and inside the match, by character count. */
const spread = (
	line: FoundText,
	text: string,
	query: string,
): Omit<Highlight, "pageId">[] => {
	const haystack = fold(text);
	const needle = fold(query);
	const boxes: Omit<Highlight, "pageId">[] = [];
	// Typed boxes can wrap, so highlight each wrapped row on its own.
	const rows = haystack.split("\n");
	const rowHeight = line.height / rows.length;
	for (const [index, row] of rows.entries()) {
		for (
			let at = row.indexOf(needle);
			at >= 0;
			at = row.indexOf(needle, at + needle.length)
		) {
			boxes.push({
				x: line.x + (line.width * at) / row.length,
				y: line.y + rowHeight * index,
				width: (line.width * needle.length) / row.length,
				height: rowHeight,
			});
		}
	}
	return boxes;
};

export interface PageMatch {
	pageId: string;
	/** The matching line, for the results list. */
	snippet: string;
	source: FoundText["source"];
	highlights: Highlight[];
}

/**
 * Matches on one page, ignoring case and accents. Handwriting also matches its runner-up
 * readings. A line read in several languages counts once.
 */
export const matchPage = (
	pageId: string,
	lines: FoundText[],
	query: string,
): PageMatch | null => {
	const needle = fold(query.trim());
	if (!needle) return null;
	let first: FoundText | undefined;
	let snippet = "";
	const highlights: Highlight[] = [];
	const matched = new Set<string>();
	for (const line of lines) {
		const reading = [line.text, ...line.alternatives].find((text) =>
			fold(text).includes(needle),
		);
		const place = `${line.source} ${line.x} ${line.y}`;
		if (!reading || matched.has(place)) continue;
		matched.add(place);
		if (!first) {
			first = line;
			snippet = reading.replaceAll("\n", " ");
		}
		for (const box of spread(line, reading, needle)) highlights.push({ pageId, ...box });
	}
	return first ? { pageId, snippet, source: first.source, highlights } : null;
};
