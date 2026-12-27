import {
	Bold,
	Italic,
	Minus,
	Plus,
	TextAlignCenter,
	TextAlignEnd,
	TextAlignStart,
} from "lucide-react-native";
import { useState } from "react";
import { type GestureResponderEvent, Pressable, ScrollView, View } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { ColorPicker } from "@/components/ui/ColorPicker";
import { IconButton } from "@/components/ui/IconButton";
import { type Anchor, measure, Popover } from "@/components/ui/Popover";
import { Slider } from "@/components/ui/Slider";
import { cn } from "@/lib/cn";
import { editPreset, type InkTool, updateTool, useToolStore } from "@/stores/tool-store";

import { FontPanel, FONTS, TextBackgroundPanel } from "./ToolSettings";

/** Widest line each tool offers, in mm. */
const MAX_WIDTH: Record<InkTool, number> = { pen: 2.5, shape: 2.5, highlighter: 14 };

const millimetres = (value: number) => `${value.toFixed(value < 3 ? 2 : 1)} mm`;

/** Colour and thickness presets. Tapping the selected one edits it. */
const InkPresetRow = ({ tool }: { tool: InkTool }) => {
	const presets = useToolStore((state) => state[tool]);
	const [editing, setEditing] = useState<{
		kind: "color" | "width";
		anchor: Anchor;
	} | null>(null);
	const edit = (kind: "color" | "width", event: GestureResponderEvent) =>
		measure(event, (anchor) => setEditing({ kind, anchor }));

	return (
		<View className="flex-row items-center">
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
			<View className="mx-2 h-6 w-px bg-border" />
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
			<Popover
				anchor={editing?.anchor ?? null}
				onClose={() => setEditing(null)}
				width={330}
			>
				{editing?.kind === "color" && (
					<ColorPicker
						value={presets.colors[presets.color] ?? presets.colors[0]!}
						onChange={(color) => editPreset(tool, { color })}
					/>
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
const TextOptions = () => {
	const text = useToolStore((state) => state.text);
	const [panel, setPanel] = useState<{ kind: TextPanel; anchor: Anchor } | null>(null);
	const open = (kind: TextPanel) => (event: GestureResponderEvent) =>
		measure(event, (anchor) => setPanel({ kind, anchor }));
	const resize = (step: number) =>
		updateTool("text", { size: Math.min(96, Math.max(6, text.size + step)) });
	const alignment = ALIGNMENTS[text.align] ?? ALIGNMENTS[0]!;
	return (
		<View className="flex-row items-center gap-1">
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

export const ToolOptions = () => {
	const active = useToolStore((state) => state.active);
	switch (active) {
		case "pen":
		case "highlighter":
		case "shape":
			return (
				<ScrollView horizontal showsHorizontalScrollIndicator={false} className="grow-0">
					<InkPresetRow key={active} tool={active} />
				</ScrollView>
			);
		case "eraser":
			return <EraserOptions />;
		case "text":
			return (
				<ScrollView horizontal showsHorizontalScrollIndicator={false} className="grow-0">
					<TextOptions />
				</ScrollView>
			);
		default:
			return (
				<AppText variant="caption" tone="muted" numberOfLines={1}>
					{HINTS[active]}
				</AppText>
			);
	}
};
