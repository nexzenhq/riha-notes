import { Path, Svg } from "react-native-svg";
import { withUniwind } from "uniwind";

interface OutlineProps {
	width: number;
	height: number;
	/** Middle of the beak, from the left of the panel. */
	beak: number;
	/** Whether the beak is on the top edge, or else on the bottom one. */
	up: boolean;
	color?: string;
	borderColor?: string;
}

const RADIUS = 19.5;
/** Room above and below the panel for the beak. */
export const BEAK_ROOM = 10;

const Outline = ({ width, height, beak, up, color, borderColor }: OutlineProps) => {
	const top = BEAK_ROOM + 0.5;
	const bottom = BEAK_ROOM + height - 0.5;
	const corner = `a${RADIUS} ${RADIUS} 0 0 1`;
	const rising = "l8.6 -7.6 q2.4 -2.1 4.8 0 l8.6 7.6";
	const hanging = "l-8.6 7.6 q-2.4 2.1 -4.8 0 l-8.6 -7.6";
	return (
		<Svg width={width} height={height + BEAK_ROOM * 2}>
			{/* Reaches half a point into the panel, or the page shows through the seam. */}
			<Path
				d={
					up ? `M${beak - 11} ${top} ${rising} Z` : `M${beak + 11} ${bottom} ${hanging} Z`
				}
				fill={color}
			/>
			<Path
				d={[
					`M${0.5 + RADIUS} ${top}`,
					up && `H${beak - 11} ${rising}`,
					`H${width - 0.5 - RADIUS} ${corner} ${RADIUS} ${RADIUS}`,
					`V${bottom - RADIUS} ${corner} ${-RADIUS} ${RADIUS}`,
					!up && `H${beak + 11} ${hanging}`,
					`H${0.5 + RADIUS} ${corner} ${-RADIUS} ${-RADIUS}`,
					`V${top + RADIUS} ${corner} ${RADIUS} ${-RADIUS} Z`,
				]
					.filter(Boolean)
					.join(" ")}
				fill="none"
				stroke={borderColor}
				strokeWidth={1}
			/>
		</Svg>
	);
};

/**
 * Border of a panel and its beak, the arrow to the button that opened it, as one line. A see-through
 * panel would show where two separate shapes overlap. Starts `BEAK_ROOM` above the panel.
 */
export const PanelOutline = withUniwind(Outline);
