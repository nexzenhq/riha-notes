import type { FoundText, Highlight } from "@/modules/rune-ink";

/** Share of the line before and inside the match, by character count. */
const spread = (
	line: FoundText,
	text: string,
	query: string,
): Omit<Highlight, "pageId">[] => {
	const haystack = text.toLowerCase();
	const needle = query.toLowerCase();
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

/** Exact matches on one page. Handwriting also matches its runner-up readings. */
export const matchPage = (
	pageId: string,
	lines: FoundText[],
	query: string,
): PageMatch | null => {
	const needle = query.trim();
	if (!needle) return null;
	let first: FoundText | undefined;
	let snippet = "";
	const highlights: Highlight[] = [];
	for (const line of lines) {
		const reading = [line.text, ...line.alternatives].find((text) =>
			text.toLowerCase().includes(needle.toLowerCase()),
		);
		if (!reading) continue;
		if (!first) {
			first = line;
			snippet = reading.replaceAll("\n", " ");
		}
		for (const box of spread(line, reading, needle)) highlights.push({ pageId, ...box });
	}
	return first ? { pageId, snippet, source: first.source, highlights } : null;
};
