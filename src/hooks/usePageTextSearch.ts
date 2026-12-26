import { useDeferredValue, useEffect, useState } from "react";

import { searchPageText } from "@/services/db";
import { indexNow, onPageIndexed } from "@/services/indexer";
import type { FoundText } from "@/modules/rune-ink";

type Rows = { pageId: string; lines: FoundText[] }[];

const NONE: Rows = [];

/** Pages whose recognized text may contain what was typed. Also returns the query they belong to. */
export const usePageTextSearch = (text: string) => {
	const query = useDeferredValue(text.trim());
	const [result, setResult] = useState({ query: "", rows: NONE });
	const searching = query !== "";
	// oxlint-disable-next-line rune/no-unreasoned-state-sync -- starts the background indexer when a search begins
	useEffect(() => {
		if (searching) indexNow();
	}, [searching]);
	// oxlint-disable-next-line rune/no-unreasoned-state-sync -- queries the SQLite text index as the user types, and again as pages are read
	useEffect(() => {
		if (!query) return;
		let current = true;
		const search = () =>
			void searchPageText(query).then((rows) => {
				if (current) setResult({ query, rows });
			});
		search();
		const stop = onPageIndexed(search);
		return () => {
			current = false;
			stop();
		};
	}, [query]);
	return { query, rows: result.query === query ? result.rows : NONE };
};
