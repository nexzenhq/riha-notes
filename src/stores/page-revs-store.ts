import { create } from "zustand";

/**
 * Counts saves per page this session. Thumbnails re-ask the native side when it changes;
 * the native cache knows whether anything really needs redrawing.
 */
const usePageRevsStore = create<Record<string, number>>()(() => ({}));

export const bumpPage = (id: string) =>
	usePageRevsStore.setState((revs) => ({ [id]: (revs[id] ?? 0) + 1 }));

export const usePageRev = (id: string) => usePageRevsStore((revs) => revs[id] ?? 0);
