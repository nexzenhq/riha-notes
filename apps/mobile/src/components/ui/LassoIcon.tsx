import { Path, Svg } from "react-native-svg";

/** Drawn for the app, as Solar has no lasso. */
export const LassoIcon = ({ size = 24, color }: { size?: number; color?: string }) => (
	<Svg
		width={size}
		height={size}
		viewBox="0 0 24 24"
		fill="none"
		stroke={color}
		strokeWidth={1.5}
		strokeLinecap="round"
	>
		<Path d="M3.704 14.467c-1.377-1.635-1.95-3.62-1.61-5.573.341-1.953 1.571-3.737 3.455-5.008 1.884-1.272 4.288-1.943 6.752-1.883 2.464.06 4.813.845 6.597 2.205 1.784 1.36 2.878 3.2 3.07 5.166.193 1.966-.528 3.92-2.026 5.485-1.497 1.566-3.665 2.635-6.087 3.001-2.422.366-4.928.003-7.036-1.018" />
		<Path d="M7 22a5 5 0 0 1-2-3.994" />
		<Path d="M7 16a2 2 0 1 1-4 0 2 2 0 0 1 4 0Z" />
	</Svg>
);
