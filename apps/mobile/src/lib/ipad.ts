import { Platform } from "react-native";

/** The iPad app shares this UI, but only part of the native engine is ported so far. */
export const isIpad = Platform.OS === "ios";

/** Stops a task that only Android can do yet. `attempt` shows the message. */
export const notOnIpadYet = (feature: string) => {
	if (isIpad) throw new Error(`${feature} is coming to iPad`);
};
