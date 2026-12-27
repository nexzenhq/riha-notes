import type { ComponentType } from "react";
import { Pressable, View } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { MenuDivider, MenuHeading, MenuItem } from "@/components/ui/MenuItem";
import { Segmented } from "@/components/ui/Segmented";
import { Slider } from "@/components/ui/Slider";
import { SwitchRow } from "@/components/ui/SwitchRow";
import { cn } from "@/lib/cn";
import { TEXT_BACKGROUNDS } from "@/lib/design-tokens";
import type { EraserMode, PenStyle, ToolType } from "@/modules/rune-ink";
import { updateTool, useToolStore } from "@/stores/tool-store";

const percent = (value: number) => `${Math.round(value * 100)}%`;

const PENS: { value: PenStyle; label: string }[] = [
	{ value: "fountain", label: "Fountain" },
	{ value: "ball", label: "Ball" },
	{ value: "brush", label: "Brush" },
	{ value: "pencil", label: "Pencil" },
];

const PenSettings = () => {
	const pen = useToolStore((state) => state.pen);
	return (
		<View className="py-2">
			<Segmented
				className="mx-4 my-2"
				options={PENS}
				value={pen.style}
				onChange={(style) => updateTool("pen", { style })}
			/>
			{pen.style !== "ball" && (
				<>
					<Slider
						label="Pressure sensitivity"
						value={pen.pressure}
						format={percent}
						onChange={(pressure) => updateTool("pen", { pressure })}
					/>
					<Slider
						label="Tip sharpness"
						value={pen.tip}
						format={percent}
						onChange={(tip) => updateTool("pen", { tip })}
					/>
				</>
			)}
			<Slider
				label="Stabilizer"
				value={pen.stabilization}
				format={percent}
				onChange={(stabilization) => updateTool("pen", { stabilization })}
			/>
			<MenuDivider />
			<SwitchRow
				label="Draw and hold for shapes"
				detail="Pause at the end of a stroke to tidy it: lines, hearts, stars, arrows and more"
				value={pen.holdForShape}
				onChange={(holdForShape) => updateTool("pen", { holdForShape })}
			/>
		</View>
	);
};

const HighlighterSettings = () => {
	const straight = useToolStore((state) => state.highlighter.straight);
	return (
		<SwitchRow
			label="Straight lines"
			detail="Keeps every highlight level"
			value={straight}
			onChange={(value) => updateTool("highlighter", { straight: value })}
		/>
	);
};

const ShapeSettings = () => {
	const { fill, snap } = useToolStore((state) => state.shape);
	return (
		<View className="py-1">
			<SwitchRow
				label="Fill shapes"
				detail="Tints closed shapes with a light version of the line colour"
				value={fill}
				onChange={(value) => updateTool("shape", { fill: value })}
			/>
			<SwitchRow
				label="Snap to other strokes"
				detail="Joins line ends that nearly touch"
				value={snap}
				onChange={(value) => updateTool("shape", { snap: value })}
			/>
		</View>
	);
};

const ERASERS: { value: EraserMode; label: string; detail: string }[] = [
	{ value: "precision", label: "Precise", detail: "Removes exactly what it touches" },
	{ value: "standard", label: "Standard", detail: "Also clears small leftovers" },
	{ value: "stroke", label: "Whole stroke", detail: "Removes a stroke in one touch" },
];

const EraserSettings = () => {
	const eraser = useToolStore((state) => state.eraser);
	return (
		<View className="py-1">
			{ERASERS.map(({ value, label, detail }) => (
				<MenuItem
					key={value}
					label={label}
					detail={detail}
					checked={eraser.mode === value}
					onPress={() => updateTool("eraser", { mode: value })}
				/>
			))}
			<MenuDivider />
			<SwitchRow
				label="Only erase highlighter"
				value={eraser.highlighterOnly}
				onChange={(highlighterOnly) => updateTool("eraser", { highlighterOnly })}
			/>
			<SwitchRow
				label="Go back to the pen after erasing"
				value={eraser.returnToPen}
				onChange={(returnToPen) => updateTool("eraser", { returnToPen })}
			/>
		</View>
	);
};

const LassoSettings = () => {
	const lasso = useToolStore((state) => state.lasso);
	return (
		<View className="py-1">
			<MenuHeading>What the lasso picks up</MenuHeading>
			<SwitchRow
				label="Handwriting"
				value={lasso.ink}
				onChange={(ink) => updateTool("lasso", { ink })}
			/>
			<SwitchRow
				label="Pictures"
				value={lasso.pictures}
				onChange={(pictures) => updateTool("lasso", { pictures })}
			/>
			<SwitchRow
				label="Text boxes"
				value={lasso.text}
				onChange={(text) => updateTool("lasso", { text })}
			/>
		</View>
	);
};

const LaserSettings = () => {
	const trail = useToolStore((state) => state.laser.trail);
	return (
		<SwitchRow
			label="Leave a trail"
			detail="Fades when you lift the pen"
			value={trail}
			onChange={(value) => updateTool("laser", { trail: value })}
		/>
	);
};

/** Order matches FAMILIES in TextLayout.kt. */
export const FONTS = ["Sans", "Serif", "Mono", "Casual", "Script", "Condensed"];
const BACKGROUNDS = [null, ...TEXT_BACKGROUNDS];

export const FontPanel = () => {
	const selected = useToolStore((state) => state.text.font);
	return (
		<View className="py-1">
			{FONTS.map((font, index) => (
				<MenuItem
					key={font}
					label={font}
					checked={selected === index}
					onPress={() => updateTool("text", { font: index })}
				/>
			))}
		</View>
	);
};

export const TextBackgroundPanel = () => {
	const selected = useToolStore((state) => state.text.background);
	return (
		<View className="pb-4">
			<MenuHeading>Background</MenuHeading>
			<View className="flex-row gap-3 px-4 py-1">
				{BACKGROUNDS.map((color) => (
					<Pressable
						key={color ?? "none"}
						accessibilityRole="radio"
						accessibilityLabel={color ? `Background ${color}` : "No background"}
						accessibilityState={{ checked: selected === color }}
						onPress={() => updateTool("text", { background: color })}
						className={cn(
							"size-10 items-center justify-center rounded-lg border-2",
							selected === color ? "border-accent" : "border-border",
						)}
						style={color ? { backgroundColor: color } : undefined}
					>
						{!color && <AppText variant="label">Off</AppText>}
					</Pressable>
				))}
			</View>
		</View>
	);
};

/** Settings opened by tapping a tool that is already active. */
export const TOOL_SETTINGS: Partial<Record<ToolType, ComponentType>> = {
	pen: PenSettings,
	highlighter: HighlighterSettings,
	shape: ShapeSettings,
	eraser: EraserSettings,
	lasso: LassoSettings,
	laser: LaserSettings,
};
