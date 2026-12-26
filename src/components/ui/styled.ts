import { Image as ExpoImage } from "expo-image";
import type { LucideIcon } from "lucide-react-native";
import { createElement } from "react";
import { withUniwind } from "uniwind";

/**
 * Third-party components wrapped once so they accept `className`.
 * Never wrap react-native components; they support `className` already.
 */
export const Image = withUniwind(ExpoImage);

interface IconProps {
	icon: LucideIcon;
	size?: number;
	color?: string;
	/** Paints the inside too, for on/off marks such as bookmarks. */
	filled?: boolean;
	strokeWidth?: number;
}

const LucideGlyph = ({
	icon,
	size = 22,
	strokeWidth = 1.9,
	filled = false,
	color,
}: IconProps) =>
	createElement(icon, {
		size,
		strokeWidth,
		color,
		fill: filled ? (color ?? "none") : "none",
	});

/** Any Lucide icon, coloured with `colorClassName="accent-*"`. */
export const Icon = withUniwind(LucideGlyph);
