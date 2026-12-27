import { create } from "zustand";

interface NoticeState {
	message: string | null;
	/** Changes with every notice, so repeating a message still restarts its timer. */
	key: number;
}

export const useNoticeStore = create<NoticeState>()(() => ({ message: null, key: 0 }));

/** Shows a short message at the bottom of the screen. */
export const notify = (message: string) =>
	useNoticeStore.setState((state) => ({ message, key: state.key + 1 }));

export const clearNotice = () => useNoticeStore.setState({ message: null });

/** Runs a task and shows its error, if any. Returns undefined when it failed. */
export const attempt = async <T>(task: () => Promise<T>): Promise<T | undefined> => {
	try {
		return await task();
	} catch (error) {
		notify(error instanceof Error ? error.message : "Something went wrong");
		return undefined;
	}
};
