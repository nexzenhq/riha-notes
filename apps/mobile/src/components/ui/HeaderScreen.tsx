import { type ReactNode, useState } from "react";
import { type HostInstance, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { TopFade } from "./TopFade";

/** Half of the fade is over the bottom of the header, half below it. */
const FADE = 40;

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
				height={height + FADE / 2}
				fade={FADE}
				tint={["from-screen/90 to-screen/75", "from-screen/75 to-screen/0"]}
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
