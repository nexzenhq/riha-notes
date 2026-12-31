import { useSyncExternalStore } from "react";
import { View } from "react-native";

import { isIpad } from "@/lib/ipad";
import { RihaInk } from "@/modules/riha-ink";

const subscribe = (onChange: () => void) => {
	const listener = RihaInk.addListener("onWindowControlsChange", onChange);
	return () => listener.remove();
};

const Space = () => {
	const width = useSyncExternalStore(subscribe, () => RihaInk.windowControlsWidth());
	return width > 0 ? <View style={{ width }} /> : null;
};

/**
 * iPadOS draws the close, minimise and resize buttons of a resized window over the app's top left corner.
 * Put this first in any row at the top of a screen. It takes no room anywhere else.
 */
export const WindowControlsSpace = () => (isIpad ? <Space /> : null);
