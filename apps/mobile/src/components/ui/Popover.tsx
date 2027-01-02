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
import { BackdropBlur } from "@/modules/riha-ink";

import { BEAK_ROOM, PanelOutline } from "./PanelOutline";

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
const BEAK_INSET = 32;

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
	const panelHeight = Math.min(height, maxHeight);
	const top = opensDown ? anchor.y + anchor.height + GAP : anchor.y - GAP - panelHeight;
	const beak = Math.min(
		Math.max(anchor.x + anchor.width / 2 - left, BEAK_INSET),
		panelWidth - BEAK_INSET,
	);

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
					"absolute overflow-hidden rounded-[20px] shadow-2xl",
					height === 0 && "opacity-0",
				)}
			>
				<BackdropBlur style={{ position: "absolute", inset: 0 }} />
				<View className="absolute inset-0 bg-menu" />
				<ScrollView
					keyboardShouldPersistTaps="handled"
					onContentSizeChange={(_, next) => setHeight(next)}
				>
					{children}
				</ScrollView>
			</View>
			{height > 0 && (
				<View
					pointerEvents="none"
					className="absolute"
					style={{ left, top: top - BEAK_ROOM }}
				>
					<PanelOutline
						width={panelWidth}
						height={panelHeight}
						beak={beak}
						up={opensDown}
						colorClassName="accent-menu"
						borderColorClassName="accent-border"
					/>
				</View>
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
