import { View } from "react-native";

import { isIpad } from "@/lib/ipad";
import { BackdropBlur } from "@/modules/riha-ink";

/**
 * Blurs and tints the top of the page, so that the clock and battery can be read over it. Only for an
 * iPad, as Android hides them while the bars float.
 */
export const TopFade = ({ height }: { height: number }) =>
	isIpad && (
		<View pointerEvents="none" className="absolute inset-x-0 top-0" style={{ height }}>
			<BackdropBlur fades style={{ position: "absolute", inset: 0 }} />
			{/* A second one over the first, so that the blur gets stronger towards the top. */}
			<BackdropBlur
				fades
				style={{ position: "absolute", top: 0, left: 0, right: 0, height: height * 0.6 }}
			/>
			<View className="absolute inset-0 bg-linear-to-b from-bar/70 via-bar/45 to-bar/0" />
		</View>
	);
