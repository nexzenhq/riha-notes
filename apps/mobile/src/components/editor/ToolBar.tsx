import { useRouter } from "expo-router";
import { useState } from "react";
import { type GestureResponderEvent, View } from "react-native";

import {
	AltArrowDownIcon,
	AltArrowUpIcon,
	CameraIcon,
	EraserIcon,
	FaceScanSquareIcon,
	GalleryIcon,
	HighlighterIcon,
	MicroscopeIcon,
	PenLineIcon,
	RedoIcon,
	RoutingIcon,
	SelectionIcon,
	TextFormatIcon,
	UndoIcon,
} from "@/components/ui/icons";
import { LassoIcon } from "@/components/ui/LassoIcon";
import { MenuDivider, MenuItem, MenuList } from "@/components/ui/MenuItem";
import { type Anchor, measure, Popover } from "@/components/ui/Popover";
import type { SolarIcon } from "@/components/ui/styled";
import { cn } from "@/lib/cn";
import type { ToolType } from "@/modules/riha-ink";
import { selectTool, useToolStore } from "@/stores/tool-store";

import { BarButton, BarDivider, BarScroll, Pill } from "./Bar";
import { ElementsPanel } from "./ElementsPanel";
import { ToolOptions } from "./ToolOptions";
import { TOOL_SETTINGS } from "./ToolSettings";

interface ToolBarProps {
	/** Full width under the brown bar, or floating at the top or bottom of the page. */
	place: "docked" | "top" | "bottom";
	/** Puts colours and widths next to the tools instead of in a second bar. */
	oneBar: boolean;
	zoomWindow: boolean;
	onZoomWindow: () => void;
	canUndo: boolean;
	canRedo: boolean;
	onUndo: () => void;
	onRedo: () => void;
	onPicture: () => void;
	onCamera: () => void;
	onElement: (id: string) => void;
	onClearPage: () => void;
}

type SlotId = ToolType | "elements";

const SLOTS: { id: SlotId; label: string; icon: SolarIcon }[] = [
	{ id: "pen", label: "Pen", icon: PenLineIcon },
	{ id: "eraser", label: "Eraser", icon: EraserIcon },
	{ id: "highlighter", label: "Highlighter", icon: HighlighterIcon },
	{ id: "lasso", label: "Lasso", icon: LassoIcon },
	{ id: "elements", label: "Elements", icon: FaceScanSquareIcon },
	{ id: "picture", label: "Picture", icon: GalleryIcon },
	{ id: "text", label: "Text", icon: TextFormatIcon },
	{ id: "shape", label: "Shapes", icon: SelectionIcon },
	{ id: "laser", label: "Laser pointer", icon: RoutingIcon },
];

/** Tools, then the active tool's presets. Tap an active tool for its settings. */
export const ToolBar = ({
	place,
	oneBar,
	zoomWindow,
	onZoomWindow,
	canUndo,
	canRedo,
	onUndo,
	onRedo,
	onPicture,
	onCamera,
	onElement,
	onClearPage,
}: ToolBarProps) => {
	const router = useRouter();
	const active = useToolStore((state) => state.active);
	const [panel, setPanel] = useState<{ id: SlotId; anchor: Anchor } | null>(null);
	/** Null until the user decides. A second bar starts closed, so it does not cover the page. */
	const [choice, setChoice] = useState<boolean | null>(null);
	const docked = place === "docked";
	const options = docked || (choice ?? oneBar);
	const Settings =
		panel && panel.id in TOOL_SETTINGS ? TOOL_SETTINGS[panel.id as ToolType] : undefined;
	const closePanel = () => setPanel(null);

	const handlePress = (id: SlotId, event: GestureResponderEvent) => {
		const again = id === active;
		if (id !== "elements") selectTool(id);
		if (id === "elements" || id === "picture" || (again && TOOL_SETTINGS[id]))
			measure(event, (anchor) => setPanel({ id, anchor }));
	};

	const row = (
		<>
			<View className="h-full shrink-0 flex-row pr-2">
				<BarButton
					icon={MicroscopeIcon}
					label="Zoom window"
					selected={zoomWindow}
					onPress={onZoomWindow}
				/>
				<BarButton icon={UndoIcon} label="Undo" disabled={!canUndo} onPress={onUndo} />
				<BarButton icon={RedoIcon} label="Redo" disabled={!canRedo} onPress={onRedo} />
			</View>
			<BarDivider />
			<BarScroll>
				{SLOTS.map(({ id, label, icon }) => (
					<BarButton
						key={id}
						icon={icon}
						label={label}
						selected={id === active}
						onPress={(event) => handlePress(id, event)}
					/>
				))}
			</BarScroll>
			<BarDivider />
			{oneBar && options && (
				<BarScroll>
					<ToolOptions />
				</BarScroll>
			)}
			{!docked && (
				<BarButton
					icon={place === "bottom" ? AltArrowUpIcon : AltArrowDownIcon}
					label={options ? "Hide colours and widths" : "Show colours and widths"}
					selected={!oneBar && options}
					onPress={() => setChoice(!options)}
				/>
			)}
		</>
	);

	return (
		<>
			{docked ? (
				<View className="h-[47px] flex-row items-center justify-center border-b border-border bg-bar px-2">
					{row}
				</View>
			) : (
				<View
					pointerEvents="box-none"
					className={cn(
						"min-w-0 shrink items-center gap-1",
						place === "bottom" && "flex-col-reverse",
					)}
				>
					<Pill className="max-w-full">{row}</Pill>
					{!oneBar && options && (
						<Pill className="max-w-full overflow-hidden px-0">
							<BarScroll>
								<ToolOptions />
							</BarScroll>
						</Pill>
					)}
				</View>
			)}
			<Popover anchor={panel?.anchor ?? null} onClose={closePanel} width={330}>
				{panel?.id === "eraser" && (
					<>
						<MenuItem
							label="Clear page"
							danger
							onPress={() => {
								closePanel();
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
								closePanel();
								router.push("/settings");
							}}
						/>
					</>
				)}
				{panel?.id === "picture" && (
					<MenuList>
						<MenuItem
							icon={GalleryIcon}
							label="Choose a picture"
							onPress={() => {
								closePanel();
								onPicture();
							}}
						/>
						<MenuItem
							icon={CameraIcon}
							label="Take a photo"
							onPress={() => {
								closePanel();
								onCamera();
							}}
						/>
					</MenuList>
				)}
				{panel?.id === "elements" && (
					<ElementsPanel
						onPick={(id) => {
							closePanel();
							onElement(id);
						}}
					/>
				)}
			</Popover>
		</>
	);
};
