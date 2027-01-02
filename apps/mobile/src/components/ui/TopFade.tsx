import type { ReactNode } from "react";
import { View } from "react-native";
import { withUniwind } from "uniwind";

import { cn } from "@/lib/cn";
import { isIpad } from "@/lib/ipad";
import { BackdropBlur, TopBlur } from "@/modules/riha-ink";

const StyledTopBlur = withUniwind(TopBlur);

interface TopFadeProps {
	/** How much of the top is blurred and tinted, or 0 for none. */
	height: number;
	/** How much of the bottom of that fades out. */
	fade: number;
	/** Gradient classes: of the part above the fade, then of the fade itself. */
	tint: [string, string];
	/** Needs the background that the children lie on. */
	className: string;
	children: ReactNode;
}

/**
 * Blurs and tints the top of its children, so that they slide away under a header or the floating bars.
 * Before Android 12 there is only the tint.
 */
export const TopFade = ({ height, fade, tint, className, children }: TopFadeProps) => (
	<View className="flex-1">
		<StyledTopBlur blurHeight={height} fade={fade} className={cn("flex-1", className)}>
			{children}
		</StyledTopBlur>
		{height > 0 && (
			<View pointerEvents="none" className="absolute inset-x-0 top-0" style={{ height }}>
				{isIpad && (
					<>
						<BackdropBlur fade={fade} style={{ position: "absolute", inset: 0 }} />
						{/* A second one over the first, so that the blur gets stronger towards the top. */}
						<BackdropBlur
							fade={height * 0.3}
							style={{
								position: "absolute",
								top: 0,
								left: 0,
								right: 0,
								height: height * 0.6,
							}}
						/>
					</>
				)}
				<View className={cn("flex-1 bg-linear-to-b", tint[0])} />
				<View className={cn("bg-linear-to-b", tint[1])} style={{ height: fade }} />
			</View>
		)}
	</View>
);
