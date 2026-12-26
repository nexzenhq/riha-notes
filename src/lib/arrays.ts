/**
 * Copying versions of `splice` and index assignment. Hermes has no `toSpliced`, `with` or
 * `toSorted` yet, even though TypeScript accepts them.
 */
export const splice = <T>(
	list: readonly T[],
	start: number,
	remove: number,
	...add: T[]
) => {
	const copy = [...list];
	copy.splice(start, remove, ...add);
	return copy;
};

export const replaceAt = <T>(list: readonly T[], index: number, value: T) =>
	splice(list, index, 1, value);
