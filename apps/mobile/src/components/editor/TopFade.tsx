import { View } from "react-native";

import { cn } from "@/lib/cn";
import { isIpad } from "@/lib/ipad";
import { BackdropBlur } from "@/modules/riha-ink";

/**
 * Blurs and tints the top of the page, so that it slides away under the bars. On an iPad the clock and
 * battery stay readable over it. On Android this is the tint only, as the canvas blurs itself (`topBlur`).
 */
export const TopFade = ({ height }: { height: number }) => (
	<View pointerEvents="none" className="absolute inset-x-0 top-0" style={{ height }}>
		{isIpad && (
			<>
				<BackdropBlur fades style={{ position: "absolute", inset: 0 }} />
				{/* A second one over the first, so that the blur gets stronger towards the top. */}
				<BackdropBlur
					fades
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
		<View
			className={cn(
				"absolute inset-0 bg-linear-to-b to-bar/0",
				isIpad ? "from-bar/70 via-bar/45" : "from-bar/50",
			)}
		/>
	</View>
);
