import { expect, test } from "bun:test";

import { arrangeEditor } from "./editor-layout";

const insets = { top: 30, bottom: 24 };
const arrange = (width: number, choice: "docked" | "floating" | "focus", strip = 0) =>
	arrangeEditor({ width, insets, choice, strip });

test("a phone floats its bars at both ends of the screen", () => {
	const phone = arrange(412, "docked");
	expect(phone.layout).toBe("floating");
	expect(phone.barTop).toBe(30 + 12 + 48 + 8);
	expect(phone.barBottom).toBe(24 + 48 + 8);
	expect(phone.oneBar).toBe(false);
});

test("the bottom bar moves above the zoom window", () => {
	expect(arrange(412, "floating", 280).bottom).toBe(288);
});

test("a tablet keeps the colours next to the tools only when there is room", () => {
	expect(arrange(854, "floating").oneBar).toBe(false);
	expect(arrange(1068, "floating").oneBar).toBe(true);
	expect(arrange(854, "docked").oneBar).toBe(true);
});

test("only floating bars cover the page", () => {
	expect(arrange(1280, "docked").barTop).toBe(0);
	expect(arrange(1280, "floating").barBottom).toBe(0);
	expect(arrange(1280, "focus").barTop).toBe(30);
});
