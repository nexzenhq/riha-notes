import { type ReactNode, useState } from "react";

import { IconButton, type IconButtonProps } from "./IconButton";
import { type Anchor, measure, Popover } from "./Popover";

interface PopoverButtonProps extends Pick<
	IconButtonProps,
	"icon" | "label" | "tone" | "size"
> {
	width?: number;
	/** Gets `close`, for items that finish the job. */
	children: (close: () => void) => ReactNode;
}

/** Icon button that opens a popover. */
export const PopoverButton = ({ width, children, ...button }: PopoverButtonProps) => {
	const [anchor, setAnchor] = useState<Anchor | null>(null);
	const close = () => setAnchor(null);
	return (
		<>
			<IconButton {...button} onPress={(event) => measure(event, setAnchor)} />
			<Popover anchor={anchor} onClose={close} width={width}>
				{children(close)}
			</Popover>
		</>
	);
};
