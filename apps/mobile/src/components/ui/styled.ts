import { Image as ExpoImage } from "expo-image";
import { type ComponentType, createElement } from "react";
import { withUniwind } from "uniwind";

/**
 * Third-party components wrapped once so they accept `className`.
 * Never wrap react-native components; they support `className` already.
 */
export const Image = withUniwind(ExpoImage);

/** Anything from `icons.ts`. */
export type SolarIcon = ComponentType<{ size?: number; color?: string }>;

interface GlyphProps {
	icon: SolarIcon;
	size?: number;
	color?: string;
}

const Glyph = ({ icon, size = 20, color }: GlyphProps) =>
	createElement(icon, { size, color });

/** Any icon from `icons.ts`, coloured with `colorClassName="accent-*"`. */
export const Icon = withUniwind(Glyph);
