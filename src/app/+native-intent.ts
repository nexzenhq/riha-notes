import type { NativeIntent } from "expo-router";

/** Turns "Open with Rune Note" on a PDF into the import screen. */
export const redirectSystemPath: NativeIntent["redirectSystemPath"] = ({ path }) =>
	/^(?:content|file):/u.test(path) ? `/import?uri=${encodeURIComponent(path)}` : path;
