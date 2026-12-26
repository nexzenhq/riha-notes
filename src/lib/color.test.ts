import { expect, test } from "bun:test";

import { hexToHsv, hsvToHex, toArgb } from "./color";

test("colours survive a trip through the picker's sliders", () => {
	for (const hex of ["#d9573f", "#2f5fb3", "#2f8a63", "#ffffff", "#000000", "#7a4fa3"]) {
		expect(hsvToHex(hexToHsv(hex))).toBe(hex);
	}
});

test("native colour ints are signed, as Kotlin expects", () => {
	expect(toArgb("#ffffff")).toBe(-1);
	expect(toArgb("#ff0000", 0)).toBe(0xff0000);
});
