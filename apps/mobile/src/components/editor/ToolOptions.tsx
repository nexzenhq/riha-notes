import {
	Bold,
	Italic,
	Minus,
	Plus,
	TextAlignCenter,
	TextAlignEnd,
	TextAlignStart,
	Trash2,
} from "lucide-react-native";
import { useState } from "react";
import { type GestureResponderEvent, Pressable, ScrollView, View } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { Button } from "@/components/ui/Button";
import { ColorPicker } from "@/components/ui/ColorPicker";
import { IconButton } from "@/components/ui/IconButton";
import { MenuDivider, MenuItem } from "@/components/ui/MenuItem";
import { type Anchor, measure, Popover } from "@/components/ui/Popover";
import { Slider } from "@/components/ui/Slider";
import { Icon } from "@/components/ui/styled";
import { splice } from "@/lib/arrays";
import { cn } from "@/lib/cn";
import { PALETTE } from "@/lib/design-tokens";
import { editPreset, type InkTool, updateTool, useToolStore } from "@/stores/tool-store";

import { FontPanel, FONTS, TextBackgroundPanel } from "./ToolSettings";

/** Widest line each tool offers, in mm. */
const MAX_WIDTH: Record<InkTool, number> = { pen: 2.5, shape: 2.5, highlighter: 14 };

const millimetres = (value: number) => `${value.toFixed(value < 3 ? 2 : 1)} mm`;

/** Picks the first unused palette shade so a newly added preset stands out right away. */
const nextDefaultColor = (tool: InkTool, existing: readonly string[]) => {
	const used = new Set(existing.map((hex) => hex.toLowerCase()));
	const shades =
		tool === "highlighter"
			? PALETTE.flatMap((column) => [column[3], column[2], column[4]])
			: PALETTE.flatMap((column) => [column[1], column[2], column[0]]);
	return shades.find((hex) => !used.has(hex)) ?? existing[0] ?? PALETTE[0][0];
};

const addColorPreset = (tool: InkTool, color: string) => {
	const { colors } = useToolStore.getState()[tool];
	updateTool(tool, { colors: [...colors, color], color: colors.length });
};

const removeColorPreset = (tool: InkTool, index: number) => {
	const { colors, color } = useToolStore.getState()[tool];
	if (colors.length <= 1) return;
	const next = splice(colors, index, 1);
	updateTool(tool, { colors: next, color: Math.min(color, next.length - 1) });
};

/** Dashed circle with a plus badge at the end of the colour presets. */
const AddColorButton = ({
	onPress,
}: {
	onPress: (event: GestureResponderEvent) => void;
}) => (
	<Pressable
		accessibilityRole="button"
		accessibilityLabel="Add colour preset"
		onPress={onPress}
		className="h-11 w-10 items-center justify-center active:opacity-70"
	>
		<View className="size-7 items-center justify-center">
			<View className="size-6 rounded-full border border-dashed border-accent" />
			<View className="absolute top-0 right-0 size-3.5 items-center justify-center rounded-full bg-accent">
				<Icon
					icon={Plus}
					size={9}
					strokeWidth={3}
					colorClassName="accent-accent-foreground"
				/>
			</View>
		</View>
	</Pressable>
);

/** Thickness and colour presets. Tapping the selected one edits it. */
const InkPresetRow = ({ tool }: { tool: InkTool }) => {
	const presets = useToolStore((state) => state[tool]);
	const [editing, setEditing] = useState<{
		kind: "color" | "width" | "addColor";
		anchor: Anchor;
	} | null>(null);
	const [draftColor, setDraftColor] = useState(
		() => presets.colors[presets.color] ?? presets.colors[0]!,
	);
	const edit = (kind: "color" | "width", event: GestureResponderEvent) =>
		measure(event, (anchor) => setEditing({ kind, anchor }));
	const openAdd = (event: GestureResponderEvent) => {
		setDraftColor(nextDefaultColor(tool, presets.colors));
		measure(event, (anchor) => setEditing({ kind: "addColor", anchor }));
	};

	return (
		<View className="flex-row items-center">
			{presets.widths.map((width, index) => {
				const selected = index === presets.width;
				return (
					<Pressable
						key={index}
						accessibilityRole="button"
						accessibilityLabel={`Thickness ${millimetres(width)}`}
						accessibilityHint={selected ? "Opens the thickness slider" : undefined}
						accessibilityState={{ selected }}
						onPress={(event) =>
							selected ? edit("width", event) : updateTool(tool, { width: index })
						}
						className={cn(
							"h-9 w-10 items-center justify-center rounded-lg",
							selected && "bg-accent-soft",
						)}
					>
						<View
							className="w-6 rounded-full bg-foreground"
							style={{ height: 1.5 + (width / MAX_WIDTH[tool]) * 13 }}
						/>
					</Pressable>
				);
			})}
			<View className="mx-2 h-6 w-px bg-border" />
			{presets.colors.map((color, index) => {
				const selected = index === presets.color;
				return (
					<Pressable
						key={index}
						accessibilityRole="button"
						accessibilityLabel={`Colour ${index + 1}, ${color}`}
						accessibilityHint={selected ? "Opens the colour picker" : undefined}
						accessibilityState={{ selected }}
						onPress={(event) =>
							selected ? edit("color", event) : updateTool(tool, { color: index })
						}
						className="h-11 w-10 items-center justify-center"
					>
						<View
							className={cn(
								"size-8 items-center justify-center rounded-full border-2",
								selected ? "border-accent" : "border-transparent",
							)}
						>
							<View
								className="size-6 rounded-full border border-muted/50"
								style={{ backgroundColor: color }}
							/>
						</View>
					</Pressable>
				);
			})}
			<AddColorButton onPress={openAdd} />
			<Popover
				anchor={editing?.anchor ?? null}
				onClose={() => setEditing(null)}
				width={330}
			>
				{editing?.kind === "color" && (
					<ScrollView className="max-h-112">
						<ColorPicker
							key={presets.color}
							value={presets.colors[presets.color] ?? presets.colors[0]!}
							onChange={(color) => editPreset(tool, { color })}
						/>
						{presets.colors.length > 1 && (
							<>
								<MenuDivider />
								<MenuItem
									icon={Trash2}
									danger
									label="Remove colour"
									onPress={() => {
										removeColorPreset(tool, presets.color);
										setEditing(null);
									}}
								/>
							</>
						)}
					</ScrollView>
				)}
				{editing?.kind === "addColor" && (
					<ScrollView className="max-h-112">
						<ColorPicker value={draftColor} onChange={setDraftColor} />
						<MenuDivider />
						<View className="flex-row justify-end gap-2 px-4 py-2">
							<Button label="Cancel" onPress={() => setEditing(null)} />
							<Button
								label="Add"
								tone="primary"
								onPress={() => {
									addColorPreset(tool, draftColor);
									setEditing(null);
								}}
							/>
						</View>
					</ScrollView>
				)}
				{editing?.kind === "width" && (
					<View className="py-2">
						<Slider
							label="Thickness"
							min={tool === "highlighter" ? 1 : 0.1}
							max={MAX_WIDTH[tool]}
							value={presets.widths[presets.width] ?? 0.5}
							format={millimetres}
							onChange={(width) => editPreset(tool, { width })}
						/>
					</View>
				)}
			</Popover>
		</View>
	);
};

const EraserOptions = () => {
	const { sizes, size } = useToolStore((state) => state.eraser);
	return (
		<View className="flex-row items-center">
			{sizes.map((diameter, index) => (
				<Pressable
					key={diameter}
					accessibilityRole="button"
					accessibilityLabel={`Eraser size ${index + 1}`}
					accessibilityState={{ selected: index === size }}
					onPress={() => updateTool("eraser", { size: index })}
					className={cn(
						"h-9 w-12 items-center justify-center rounded-lg",
						index === size && "bg-accent-soft",
					)}
				>
					<View
						className="rounded-full border-2 border-foreground"
						style={{ width: 9 + index * 7, height: 9 + index * 7 }}
					/>
				</Pressable>
			))}
		</View>
	);
};

const ALIGNMENTS = [
	{ icon: TextAlignStart, label: "Align left" },
	{ icon: TextAlignCenter, label: "Align centre" },
	{ icon: TextAlignEnd, label: "Align right" },
];

type TextPanel = "font" | "color" | "background";

/** Font, size, alignment, colour and background, in GoodNotes 5 order. */
const TextOptions = ({ wrap = false }: { wrap?: boolean }) => {
	const text = useToolStore((state) => state.text);
	const [panel, setPanel] = useState<{ kind: TextPanel; anchor: Anchor } | null>(null);
	const open = (kind: TextPanel) => (event: GestureResponderEvent) =>
		measure(event, (anchor) => setPanel({ kind, anchor }));
	const resize = (step: number) =>
		updateTool("text", { size: Math.min(96, Math.max(6, text.size + step)) });
	const alignment = ALIGNMENTS[text.align] ?? ALIGNMENTS[0]!;
	return (
		<View
			className={cn("flex-row items-center gap-1", wrap && "flex-wrap justify-center")}
		>
			<Pressable
				accessibilityRole="button"
				accessibilityLabel={`Font, ${FONTS[text.font]}`}
				onPress={open("font")}
				className="h-9 min-w-24 items-center justify-center rounded-lg bg-raised px-3"
			>
				<AppText variant="callout" className="font-sans-medium">
					{FONTS[text.font]}
				</AppText>
			</Pressable>
			<View className="flex-row items-center">
				<IconButton
					icon={Minus}
					label="Smaller text"
					size={16}
					className="w-8"
					onPress={() => resize(-1)}
				/>
				<AppText variant="callout" className="min-w-6 text-center font-sans-medium">
					{Math.round(text.size)}
				</AppText>
				<IconButton
					icon={Plus}
					label="Larger text"
					size={16}
					className="w-8"
					onPress={() => resize(1)}
				/>
			</View>
			<IconButton
				icon={alignment.icon}
				label={alignment.label}
				size={18}
				onPress={() =>
					updateTool("text", { align: (text.align + 1) % ALIGNMENTS.length })
				}
			/>
			<Pressable
				accessibilityRole="button"
				accessibilityLabel="Text colour"
				onPress={open("color")}
				className="size-10 items-center justify-center"
			>
				<View
					className="size-6 rounded-full border border-muted/50"
					style={{ backgroundColor: text.color }}
				/>
			</Pressable>
			<Pressable
				accessibilityRole="button"
				accessibilityLabel="Text background"
				onPress={open("background")}
				className="size-10 items-center justify-center"
			>
				<View
					className="size-6 rounded-md border-2 border-muted/50"
					style={text.background ? { backgroundColor: text.background } : undefined}
				/>
			</Pressable>
			<IconButton
				icon={Bold}
				label="Bold"
				size={18}
				selected={text.bold}
				onPress={() => updateTool("text", { bold: !text.bold })}
			/>
			<IconButton
				icon={Italic}
				label="Italic"
				size={18}
				selected={text.italic}
				onPress={() => updateTool("text", { italic: !text.italic })}
			/>
			<Popover anchor={panel?.anchor ?? null} onClose={() => setPanel(null)} width={330}>
				{panel?.kind === "font" && <FontPanel />}
				{panel?.kind === "background" && <TextBackgroundPanel />}
				{panel?.kind === "color" && (
					<ColorPicker
						value={text.color}
						onChange={(color) => updateTool("text", { color })}
					/>
				)}
			</Popover>
		</View>
	);
};

const HINTS = {
	lasso: "Circle anything to move, copy or restyle it",
	picture: "Tap a picture to move or resize it",
	laser: "Points without leaving a mark",
	hand: "",
} as const;

/** Width presets, thickness slider, colour presets and palette in one popover for narrow screens. */
const CompactInkOptions = ({ tool }: { tool: InkTool }) => {
	const presets = useToolStore((state) => state[tool]);
	return (
		<ScrollView className="max-h-112">
			<View className="flex-row items-center justify-center gap-1 pt-3">
				{presets.widths.map((width, index) => {
					const selected = index === presets.width;
					return (
						<Pressable
							key={index}
							accessibilityRole="button"
							accessibilityLabel={`Thickness ${millimetres(width)}`}
							accessibilityState={{ selected }}
							onPress={() => updateTool(tool, { width: index })}
							className={cn(
								"h-9 w-12 items-center justify-center rounded-lg",
								selected && "bg-accent-soft",
							)}
						>
							<View
								className="w-6 rounded-full bg-foreground"
								style={{ height: 1.5 + (width / MAX_WIDTH[tool]) * 13 }}
							/>
						</Pressable>
					);
				})}
			</View>
			<Slider
				label="Thickness"
				min={tool === "highlighter" ? 1 : 0.1}
				max={MAX_WIDTH[tool]}
				value={presets.widths[presets.width] ?? 0.5}
				format={millimetres}
				onChange={(width) => editPreset(tool, { width })}
			/>
			<MenuDivider />
			<View className="flex-row flex-wrap items-center justify-center gap-1 px-2 pt-2">
				{presets.colors.map((color, index) => {
					const selected = index === presets.color;
					return (
						<Pressable
							key={index}
							accessibilityRole="button"
							accessibilityLabel={`Colour ${index + 1}, ${color}`}
							accessibilityState={{ selected }}
							onPress={() => updateTool(tool, { color: index })}
							className="h-11 w-10 items-center justify-center"
						>
							<View
								className={cn(
									"size-8 items-center justify-center rounded-full border-2",
									selected ? "border-accent" : "border-transparent",
								)}
							>
								<View
									className="size-6 rounded-full border border-muted/50"
									style={{ backgroundColor: color }}
								/>
							</View>
						</Pressable>
					);
				})}
				<AddColorButton
					onPress={() => addColorPreset(tool, nextDefaultColor(tool, presets.colors))}
				/>
			</View>
			<ColorPicker
				key={`${presets.color}:${presets.colors.length}`}
				value={presets.colors[presets.color] ?? presets.colors[0]!}
				onChange={(color) => editPreset(tool, { color })}
			/>
			{presets.colors.length > 1 && (
				<>
					<MenuDivider />
					<MenuItem
						icon={Trash2}
						danger
						label="Remove colour"
						onPress={() => removeColorPreset(tool, presets.color)}
					/>
				</>
			)}
		</ScrollView>
	);
};

/** Pinned right-edge button on narrow screens that opens the active tool's presets in a popover. */
export const ToolOptionsButton = () => {
	const active = useToolStore((state) => state.active);
	const dotColor = useToolStore((state) => {
		switch (state.active) {
			case "pen":
			case "highlighter":
			case "shape": {
				const presets = state[state.active];
				return presets.colors[presets.color] ?? presets.colors[0] ?? null;
			}
			case "text":
				return state.text.color;
			default:
				return null;
		}
	});
	const [anchor, setAnchor] = useState<Anchor | null>(null);

	if (
		active !== "pen" &&
		active !== "highlighter" &&
		active !== "shape" &&
		active !== "eraser" &&
		active !== "text"
	) {
		return null;
	}

	return (
		<>
			<View className="mx-1 h-6 w-px shrink-0 bg-border" />
			<Pressable
				accessibilityRole="button"
				accessibilityLabel="Tool options"
				accessibilityState={{ expanded: Boolean(anchor) }}
				onPress={(event) => measure(event, setAnchor)}
				className={cn(
					"mr-1 size-11 shrink-0 items-center justify-center rounded-xl active:bg-raised",
					anchor && "bg-accent-soft",
				)}
			>
				<View className="w-5 items-start gap-1">
					<View className="h-0.5 w-3 rounded-full bg-foreground" />
					<View className="h-0.5 w-5 rounded-full bg-foreground" />
					<View className="h-0.5 w-4 rounded-full bg-foreground" />
				</View>
				{dotColor && (
					<View
						className="absolute top-2 right-2 size-2.5 rounded-full border border-muted/60"
						style={{ backgroundColor: dotColor }}
					/>
				)}
			</Pressable>
			<Popover anchor={anchor} onClose={() => setAnchor(null)} width={330}>
				{(active === "pen" || active === "highlighter" || active === "shape") && (
					<CompactInkOptions key={active} tool={active} />
				)}
				{active === "eraser" && (
					<View className="items-center py-3">
						<EraserOptions />
					</View>
				)}
				{active === "text" && (
					<View className="p-2">
						<TextOptions wrap />
					</View>
				)}
			</Popover>
		</>
	);
};

export const ToolOptions = () => {
	const active = useToolStore((state) => state.active);
	switch (active) {
		case "pen":
		case "highlighter":
		case "shape":
			return <InkPresetRow key={active} tool={active} />;
		case "eraser":
			return <EraserOptions />;
		case "text":
			return <TextOptions />;
		default:
			return (
				<AppText variant="caption" tone="muted" numberOfLines={1}>
					{HINTS[active]}
				</AppText>
			);
	}
};
