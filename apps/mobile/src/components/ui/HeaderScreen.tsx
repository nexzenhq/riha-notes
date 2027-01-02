import { type ReactNode, useState } from "react";
import { type HostInstance, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { isIpad } from "@/lib/ipad";

import { TopFade } from "./TopFade";

/** How far below the status bar the fade ends. As in GoodNotes, like the rest of it. */
const END = 80;
/** How much of the whole height fades. A share, so that it looks the same under the taller status bar of a phone. */
const FADE = 0.625;
/** The blurs that an iPad stacks add up to a bit more than the strongest one. */
const BLUR = isIpad ? 2 : 2.35;
/** Least room above a list, so that its first item is not blurred before it scrolls. */
const LEAST = 60;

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
				fade={(insets.top + END) * FADE}
				blur={BLUR}
				tint="screen"
				opacity={0.6}
				className="bg-screen"
			>
				{children(Math.max(height, insets.top + LEAST))}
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
