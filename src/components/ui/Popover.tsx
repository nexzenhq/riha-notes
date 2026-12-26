import { type ReactNode, useState } from "react";
import {
	type GestureResponderEvent,
	Modal,
	Pressable,
	ScrollView,
	useWindowDimensions,
	View,
} from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { cn } from "@/lib/cn";

export interface Anchor {
	x: number;
	y: number;
	width: number;
	height: number;
}

interface PopoverProps {
	/** Where the pressed button is, or null while closed. */
	anchor: Anchor | null;
	onClose: () => void;
	width?: number;
	children: ReactNode;
}

const MARGIN = 10;

/** Panel that opens next to a button: below it if there is room, otherwise above. */
export const Popover = ({ anchor, onClose, width = 300, children }: PopoverProps) => {
	const window = useWindowDimensions();
	const insets = useSafeAreaInsets();
	const [height, setHeight] = useState(0);
	if (!anchor) return null;

	const panelWidth = Math.min(width, window.width - MARGIN * 2);
	const left = Math.min(
		Math.max(MARGIN, anchor.x + anchor.width / 2 - panelWidth / 2),
		window.width - panelWidth - MARGIN,
	);
	const below = window.height - insets.bottom - anchor.y - anchor.height - MARGIN * 2;
	const above = anchor.y - insets.top - MARGIN * 2;
	const opensDown = height <= below || below >= above;
	const maxHeight = Math.max(120, opensDown ? below : above);
	const top = opensDown
		? anchor.y + anchor.height + 6
		: anchor.y - 6 - Math.min(height, maxHeight);

	return (
		<Modal
			transparent
			// A closing fade would swallow the first pen strokes made after the panel.
			animationType="none"
			statusBarTranslucent
			navigationBarTranslucent
			supportedOrientations={["portrait", "landscape"]}
			onRequestClose={onClose}
		>
			<Pressable
				accessibilityLabel="Close"
				className="absolute inset-0"
				onPressIn={onClose}
				onPress={onClose}
			/>
			<View
				style={{ left, top, width: panelWidth, maxHeight }}
				className={cn(
					"absolute overflow-hidden rounded-2xl border border-border bg-card shadow-2xl",
					height === 0 && "opacity-0",
				)}
			>
				<ScrollView
					keyboardShouldPersistTaps="handled"
					onContentSizeChange={(_, next) => setHeight(next)}
				>
					{children}
				</ScrollView>
			</View>
		</Modal>
	);
};

/** Measures whatever was pressed, for `Popover`. Call it from an `onPress`. */
export const measure = (
	{ currentTarget }: GestureResponderEvent,
	done: (anchor: Anchor) => void,
) => {
	if (typeof currentTarget === "number") return;
	currentTarget.measureInWindow((x, y, width, height) => done({ x, y, width, height }));
};
