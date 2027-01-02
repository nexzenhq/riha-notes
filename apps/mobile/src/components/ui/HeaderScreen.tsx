import { type ReactNode, useState } from "react";
import { type HostInstance, type LayoutChangeEvent, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { isIpad } from "@/lib/ipad";

import { EdgeFade } from "./EdgeFade";

/** The blurs that an iPad stacks add up to a bit more than the strongest one. */
const BLUR = isIpad ? 2 : 2.35;
/** Least room above a list, so that its first item is not blurred before it scrolls. */
const LEAST = 60;

/**
 * Ends 80 below the status bar, as in GoodNotes, like the rest of it. The part that fades is a share of the whole, so
 * that it looks the same under the taller status bar of a phone.
 */
const topEdge = (inset: number) => ({
	height: inset + 80,
	fade: (inset + 80) * 0.625,
	opacity: 0.6,
});

/** Starts to fade at the icons of the footer, and has more tint: the small labels there have to be readable over a white page. */
const bottomEdge = (footer: number) => ({
	height: footer + 56,
	fade: 72,
	opacity: 0.85,
});

/** The height of a view, and the props that view needs. */
const useHeight = () => {
	const [height, setHeight] = useState(0);
	const props = {
		/** Measured before the first frame is shown, so that the list does not jump. */
		ref: (view: HostInstance | null) => {
			if (view) setHeight(view.getBoundingClientRect().height);
		},
		onLayout: ({ nativeEvent }: LayoutChangeEvent) =>
			setHeight(nativeEvent.layout.height),
	};
	return [height, props] as const;
};

interface HeaderScreenProps {
	/** Everything that stays at the top. */
	header: ReactNode;
	/** Everything that stays at the bottom. */
	footer?: ReactNode;
	/** The list, which has to leave `top` free above its first item and `bottom` below its last one. */
	children: (top: number, bottom: number) => ReactNode;
}

/** A list that scrolls away under its header and footer, softly. */
export const HeaderScreen = ({ header, footer, children }: HeaderScreenProps) => {
	const insets = useSafeAreaInsets();
	const [top, headerProps] = useHeight();
	const [footerHeight, footerProps] = useHeight();
	const bottom = footer ? bottomEdge(footerHeight) : undefined;
	return (
		<View className="flex-1">
			<EdgeFade
				top={topEdge(insets.top)}
				bottom={bottom}
				blur={BLUR}
				tint="screen"
				className="bg-screen"
			>
				{children(Math.max(top, insets.top + LEAST), bottom?.height ?? 0)}
			</EdgeFade>
			<View
				{...headerProps}
				className="absolute inset-x-0 top-0"
				style={{ paddingTop: insets.top }}
			>
				{header}
			</View>
			{footer && (
				<View
					{...footerProps}
					className="absolute inset-x-0 bottom-0"
					style={{ paddingBottom: insets.bottom }}
				>
					{footer}
				</View>
			)}
		</View>
	);
};
