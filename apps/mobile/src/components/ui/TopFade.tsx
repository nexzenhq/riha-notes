import type { ReactNode } from "react";
import { useColorScheme, View } from "react-native";
import { withUniwind } from "uniwind";

import { cn } from "@/lib/cn";
import { THEME_COLORS } from "@/lib/design-tokens";
import { isIpad } from "@/lib/ipad";
import { BackdropBlur, TopBlur } from "@/modules/riha-ink";

const StyledTopBlur = withUniwind(TopBlur);

/** Starts and ends slowly, as an even fade shows an edge at both ends. The native blurs follow the same curve. */
const EASE = Array.from({ length: 11 }, (_, step) => {
	const at = step / 10;
	return 1 - at * at * (3 - 2 * at);
});

/**
 * An iPad can only blur evenly, so stronger blurs lie over fainter ones that reach further down. `share`
 * is how much of the full blur each one has. `from` and `to` are where each one fades out, as parts of the whole fade.
 */
const LAYERS = [
	{ share: 0.26, from: 0.65, to: 1 },
	{ share: 0.52, from: 0.35, to: 0.85 },
	{ share: 1, from: 0, to: 0.65 },
];

interface TopFadeProps {
	/** How much of the top is blurred and tinted, or 0 for none. */
	height: number;
	/** How much of the bottom of that fades out. */
	fade: number;
	/** How far out of focus it is above the fade. */
	blur: number;
	tint: "screen" | "bar";
	/** How much the tint covers above the fade, from 0 to 1. */
	opacity: number;
	/** Needs the background that the children lie on. */
	className: string;
	children: ReactNode;
}

/**
 * Blurs and tints the top of its children, so that they slide away under a header or the floating bars.
 * Before Android 12 there is only the tint.
 */
export const TopFade = ({
	height,
	fade,
	blur,
	tint,
	opacity,
	className,
	children,
}: TopFadeProps) => {
	const color = THEME_COLORS[useColorScheme() === "dark" ? "dark" : "light"][tint];
	const stops = EASE.map((step, index) => {
		const alpha = Math.round(step * opacity * 255)
			.toString(16)
			.padStart(2, "0");
		const at = height - fade + (fade * index) / (EASE.length - 1);
		return `${color}${alpha} ${at}px`;
	});
	return (
		<View className="flex-1">
			<StyledTopBlur
				blurHeight={height}
				fade={fade}
				strength={blur}
				className={cn("flex-1", className)}
			>
				{children}
			</StyledTopBlur>
			{height > 0 && (
				<View
					pointerEvents="none"
					className="absolute inset-x-0 top-0"
					style={{ height }}
				>
					{isIpad &&
						LAYERS.map(({ share, from, to }) => (
							<BackdropBlur
								key={share}
								strength={blur * share}
								fade={fade * (to - from)}
								style={{
									position: "absolute",
									top: 0,
									left: 0,
									right: 0,
									height: height - fade * (1 - to),
								}}
							/>
						))}
					<View
						className="absolute inset-0"
						style={{
							experimental_backgroundImage: `linear-gradient(to bottom, ${stops.join(", ")})`,
						}}
					/>
				</View>
			)}
		</View>
	);
};
