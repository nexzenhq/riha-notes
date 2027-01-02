import { type ReactNode, useState } from "react";
import { type HostInstance, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { TopFade } from "./TopFade";

/**
 * How far below the status bar the fade ends: where a list starts under a header of one row, so that nothing
 * is blurred before it scrolls. A taller header does not make it longer, as its other rows have backgrounds.
 */
const END = 72;
const FADE = 60;

interface HeaderScreenProps {
	/** Everything that stays at the top. */
	header: ReactNode;
	/** The list, which has to leave `top` free above its first item. */
	children: (top: number) => ReactNode;
}

/** A list that scrolls away under its header, softly. */
export const HeaderScreen = ({ header, children }: HeaderScreenProps) => {
	const insets = useSafeAreaInsets();
	const [height, setHeight] = useState(0);
	/** Measured before the first frame is shown, so that the list does not jump. */
	const measureHeader = (view: HostInstance | null) => {
		if (view) setHeight(view.getBoundingClientRect().height);
	};
	return (
		<View className="flex-1">
			<TopFade
				height={insets.top + END}
				fade={FADE}
				tint="screen"
				opacity={0.9}
				className="bg-screen"
			>
				{children(height)}
			</TopFade>
			<View
				ref={measureHeader}
				onLayout={({ nativeEvent }) => setHeight(nativeEvent.layout.height)}
				className="absolute inset-x-0 top-0"
				style={{ paddingTop: insets.top }}
			>
				{header}
			</View>
		</View>
	);
};
