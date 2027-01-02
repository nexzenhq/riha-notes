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
/** Between the button and the panel. The beak fills it. */
const GAP = 8;
/** Keeps the beak off the panel's round corners. */
const BEAK_INSET = 26;

interface BeakProps {
	/** Where it points, and the panel edge it grows out of. */
	x: number;
	edge: number;
	/** Horizontal extent of the panel. */
	left: number;
	width: number;
	up: boolean;
}

/** Little arrow from a panel to the button that opened it. Goes after the panel, to cover its border. */
export const Beak = ({ x, edge, left, width, up }: BeakProps) => (
	<View
		pointerEvents="none"
		className={cn(
			"absolute size-4 rotate-45 border-border bg-card",
			up ? "rounded-tl-sm border-t border-l" : "rounded-br-sm border-r border-b",
		)}
		style={{
			left: Math.min(Math.max(x, left + BEAK_INSET), left + width - BEAK_INSET) - 8,
			top: edge - (up ? 7 : 9),
		}}
	/>
);

/** Panel that opens next to a button and points at it: below it if there is room, otherwise above. */
export const Popover = ({ anchor, onClose, width = 320, children }: PopoverProps) => {
	const window = useWindowDimensions();
	const insets = useSafeAreaInsets();
	const [height, setHeight] = useState(0);
	if (!anchor) return null;

	const panelWidth = Math.min(width, window.width - MARGIN * 2);
	const left = Math.min(
		Math.max(MARGIN, anchor.x + anchor.width / 2 - panelWidth / 2),
		window.width - panelWidth - MARGIN,
	);
	const below = window.height - insets.bottom - anchor.y - anchor.height - GAP - MARGIN;
	const above = anchor.y - insets.top - GAP - MARGIN;
	const opensDown = height <= below || below >= above;
	const maxHeight = Math.max(120, opensDown ? below : above);
	const top = opensDown
		? anchor.y + anchor.height + GAP
		: anchor.y - GAP - Math.min(height, maxHeight);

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
					"absolute overflow-hidden rounded-[20px] border border-border bg-card shadow-2xl",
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
			{height > 0 && (
				<Beak
					x={anchor.x + anchor.width / 2}
					edge={opensDown ? top : anchor.y - GAP}
					left={left}
					width={panelWidth}
					up={opensDown}
				/>
			)}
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
