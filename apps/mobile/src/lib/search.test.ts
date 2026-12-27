import { expect, test } from "bun:test";

import type { FoundText } from "@/modules/riha-ink/src/RihaInk";

import { matchPage } from "./search";

const line = (text: string, alternatives: string[] = []): FoundText => ({
	text,
	alternatives,
	source: "handwriting",
	x: 100,
	y: 50,
	width: 200,
	height: 20,
});

test("highlights the matching part of a line", () => {
	const match = matchPage("p", [line("buy milk today")], "MILK");
	expect(match?.snippet).toBe("buy milk today");
	expect(match?.highlights).toHaveLength(1);
	expect(match?.highlights[0]?.x).toBeCloseTo(100 + (200 * 4) / 14);
	expect(match?.highlights[0]?.width).toBeCloseTo((200 * 4) / 14);
});

test("falls back to another reading of messy handwriting", () => {
	expect(matchPage("p", [line("bvy milk", ["buy milk"])], "buy")?.snippet).toBe(
		"buy milk",
	);
});

test("finds the right row of wrapped typed text", () => {
	const match = matchPage("p", [line("first row\nsecond row")], "second");
	expect(match?.highlights[0]?.y).toBe(60);
});

test("ignores case and accents", () => {
	for (const query of ["ÁGUA", "agua", "água"])
		expect(matchPage("p", [line("A Água")], query)?.highlights).toHaveLength(1);
	expect(matchPage("p", [line("আমার খাতা")], "খাতা")?.highlights).toHaveLength(1);
	expect(matchPage("p", [line("আমার খাতা")], "খত")).toBeNull();
});

test("highlights a line once when two languages read the same word", () => {
	const match = matchPage("p", [line("total 5"), line("total S")], "total");
	expect(match?.highlights).toHaveLength(1);
});

test("ignores blank queries and pages without a match", () => {
	expect(matchPage("p", [line("hello")], "  ")).toBeNull();
	expect(matchPage("p", [line("hello")], "bye")).toBeNull();
});
