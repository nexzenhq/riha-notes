import {
	Camera,
	Eraser,
	Highlighter,
	Image,
	Lasso,
	type LucideIcon,
	Maximize2,
	Minimize2,
	PenLine,
	Pointer,
	Shapes,
	Sticker,
	Type,
	ZoomIn,
} from "lucide-react-native";
import { useRouter } from "expo-router";
import { useState } from "react";
import {
	type GestureResponderEvent,
	ScrollView,
	useWindowDimensions,
	View,
} from "react-native";

import { IconButton } from "@/components/ui/IconButton";
import { MenuDivider, MenuItem } from "@/components/ui/MenuItem";
import { type Anchor, measure, Popover } from "@/components/ui/Popover";
import type { ToolType } from "@/modules/rune-ink";
import { selectTool, useToolStore } from "@/stores/tool-store";

import { ElementsPanel } from "./ElementsPanel";
import { ToolOptions } from "./ToolOptions";
import { TOOL_SETTINGS } from "./ToolSettings";

interface ToolBarProps {
	fullScreen: boolean;
	onFullScreen: () => void;
	zoomWindow: boolean;
	onZoomWindow: () => void;
	onPicture: () => void;
	onCamera: () => void;
	onElement: (id: string) => void;
	onClearPage: () => void;
}

type SlotId = ToolType | "elements" | "camera";

const SLOTS: { id: SlotId; label: string; icon: LucideIcon }[] = [
	{ id: "pen", label: "Pen", icon: PenLine },
	{ id: "eraser", label: "Eraser", icon: Eraser },
	{ id: "highlighter", label: "Highlighter", icon: Highlighter },
	{ id: "shape", label: "Shapes", icon: Shapes },
	{ id: "lasso", label: "Lasso", icon: Lasso },
	{ id: "elements", label: "Elements", icon: Sticker },
	{ id: "picture", label: "Picture", icon: Image },
	{ id: "camera", label: "Camera", icon: Camera },
	{ id: "text", label: "Text", icon: Type },
	{ id: "laser", label: "Laser pointer", icon: Pointer },
];

/** Tools on the left, the active tool's presets on the right. Tap an active tool for its settings. */
export const ToolBar = ({
	fullScreen,
	onFullScreen,
	zoomWindow,
	onZoomWindow,
	onPicture,
	onCamera,
	onElement,
	onClearPage,
}: ToolBarProps) => {
	const router = useRouter();
	const active = useToolStore((state) => state.active);
	const [panel, setPanel] = useState<{ id: SlotId; anchor: Anchor } | null>(null);
	const wide = useWindowDimensions().width >= 840;
	const Settings =
		panel && panel.id in TOOL_SETTINGS ? TOOL_SETTINGS[panel.id as ToolType] : undefined;

	const open = (id: SlotId, event: GestureResponderEvent) =>
		measure(event, (anchor) => setPanel({ id, anchor }));
	const handlePress = (id: SlotId, event: GestureResponderEvent) => {
		if (id === "camera") return onCamera();
		if (id === "elements") return open(id, event);
		if (id === "picture" && active === "picture") return onPicture();
		if (id === active) {
			if (TOOL_SETTINGS[id]) open(id, event);
			return;
		}
		selectTool(id);
		if (id === "picture") onPicture();
	};

	const tools = (
		<View className="flex-row items-center">
			{/* First, so it stays in the same place and in view on a narrow screen. */}
			<IconButton
				icon={fullScreen ? Minimize2 : Maximize2}
				label={fullScreen ? "Show the top bar" : "Full screen"}
				size={20}
				selected={fullScreen}
				onPress={onFullScreen}
			/>
			<IconButton
				icon={ZoomIn}
				label="Zoom window"
				selected={zoomWindow}
				onPress={onZoomWindow}
			/>
			<View className="mx-1 h-6 w-px bg-border" />
			{SLOTS.map(({ id, label, icon }) => (
				<IconButton
					key={id}
					icon={icon}
					label={label}
					selected={id === active}
					onPress={(event) => handlePress(id, event)}
				/>
			))}
		</View>
	);

	return (
		<View className="border-t border-border bg-bar">
			{wide ? (
				<View className="h-12 flex-row items-center justify-center gap-3 px-2">
					{tools}
					<View className="h-6 w-px bg-border" />
					<ToolOptions />
				</View>
			) : (
				<>
					<ScrollView
						horizontal
						showsHorizontalScrollIndicator={false}
						contentContainerClassName="min-w-full justify-center px-1"
					>
						{tools}
					</ScrollView>
					<View className="h-11 items-center justify-center border-t border-border">
						<ToolOptions />
					</View>
				</>
			)}
			<Popover anchor={panel?.anchor ?? null} onClose={() => setPanel(null)} width={330}>
				{panel?.id === "eraser" && (
					<>
						<MenuItem
							label="Clear page"
							danger
							onPress={() => {
								setPanel(null);
								onClearPage();
							}}
						/>
						<MenuDivider />
					</>
				)}
				{Settings && (
					<>
						<Settings />
						<MenuDivider />
						<MenuItem
							label="Stylus and palm rejection"
							onPress={() => {
								setPanel(null);
								router.push("/settings");
							}}
						/>
					</>
				)}
				{panel?.id === "elements" && (
					<ElementsPanel
						onPick={(id) => {
							setPanel(null);
							onElement(id);
						}}
					/>
				)}
			</Popover>
		</View>
	);
};
