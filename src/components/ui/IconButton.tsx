import type { LucideIcon } from "lucide-react-native";
import { type GestureResponderEvent, Pressable } from "react-native";

import { cn } from "@/lib/cn";

import { Icon } from "./styled";

export interface IconButtonProps {
	icon: LucideIcon;
	label: string;
	onPress: (event: GestureResponderEvent) => void;
	selected?: boolean;
	disabled?: boolean;
	/** Fills the glyph, for on/off marks such as bookmarks. */
	filled?: boolean;
	/** `nav` is for the dark bar at the top of the editor. */
	tone?: "default" | "accent" | "muted" | "nav";
	size?: number;
	className?: string;
}

const TONE_CLASSES = {
	default: "accent-foreground",
	accent: "accent-accent",
	muted: "accent-muted",
	nav: "accent-nav-foreground",
} as const;

/** 44pt square toolbar button. `label` is read aloud by screen readers. */
export const IconButton = ({
	icon,
	label,
	onPress,
	selected,
	disabled,
	filled,
	tone = "default",
	size = 22,
	className,
}: IconButtonProps) => {
	const nav = tone === "nav";
	const color = TONE_CLASSES[!nav && (selected || filled) ? "accent" : tone];
	return (
		<Pressable
			accessibilityRole="button"
			accessibilityLabel={label}
			accessibilityState={{ selected: Boolean(selected), disabled: Boolean(disabled) }}
			disabled={disabled}
			onPress={onPress}
			className={cn(
				"size-11 items-center justify-center rounded-xl",
				nav ? "active:bg-nav-soft" : "active:bg-raised",
				selected && (nav ? "bg-nav-soft" : "bg-accent-soft"),
				disabled && "opacity-30",
				className,
			)}
		>
			<Icon icon={icon} size={size} colorClassName={color} filled={filled} />
		</Pressable>
	);
};
