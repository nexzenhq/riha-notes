import { ArrowLeft, ArrowRight, CornerDownLeft, X } from "lucide-react-native";
import { View } from "react-native";

import { IconButton } from "@/components/ui/IconButton";

interface ZoomWindowBarProps {
	/** Canvas height in dp; the native strip takes the same share of it. */
	canvasHeight: number;
	onStep: (direction: "forward" | "back" | "line") => void;
	onClose: () => void;
}

/** Matches `ZoomWindow.layout` in Kotlin and Swift. */
const stripHeight = (canvasHeight: number) => Math.min(canvasHeight * 0.4, 280);

/** Buttons that sit on top of the magnified writing strip. */
export const ZoomWindowBar = ({ canvasHeight, onStep, onClose }: ZoomWindowBarProps) => (
	<View
		className="absolute right-3 flex-row rounded-xl border border-border bg-bar shadow-md"
		style={{ bottom: stripHeight(canvasHeight) + 8 }}
	>
		<IconButton
			icon={ArrowLeft}
			label="Move back"
			size={20}
			onPress={() => onStep("back")}
		/>
		<IconButton
			icon={ArrowRight}
			label="Move forward"
			size={20}
			onPress={() => onStep("forward")}
		/>
		<IconButton
			icon={CornerDownLeft}
			label="Next line"
			size={20}
			onPress={() => onStep("line")}
		/>
		<IconButton icon={X} label="Close zoom window" size={20} onPress={onClose} />
	</View>
);
