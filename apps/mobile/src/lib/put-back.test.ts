import { expect, test } from "bun:test";

import type { Page } from "@/types/library";

import { putBack } from "./put-back";

const pages = (ids: string): Page[] =>
	[...ids].map((id) => ({
		id,
		width: 1,
		height: 1,
		paper: "blank",
		color: "",
		bookmarked: false,
	}));

const result = (now: string, deleted: string, positions: number[]) =>
	putBack(pages(now), pages(deleted), positions)
		.map((page) => page.id)
		.join("");

test("deleted pages return to where they were", () => {
	expect(result("ace", "bd", [1, 3])).toBe("abcde");
	expect(result("c", "ab", [0, 1])).toBe("abc");
});

test("a note that got shorter takes them at its end", () => {
	expect(result("a", "xy", [5, 9])).toBe("axy");
});

test("pages a backup already brought back are not doubled", () => {
	expect(result("abc", "b", [1])).toBe("abc");
});
