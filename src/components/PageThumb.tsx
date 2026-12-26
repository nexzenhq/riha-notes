import { useEffect, useState } from "react";
import { PixelRatio, View } from "react-native";

import { Image } from "@/components/ui/styled";
import { cn } from "@/lib/cn";
import { pageSpec } from "@/lib/page-spec";
import { RuneInk } from "@/modules/rune-ink";
import { usePageRev } from "@/stores/page-revs-store";
import type { Page } from "@/types/library";

interface PageThumbProps {
	page: Page;
	/** Width in dp; height follows the page. */
	width: number;
	className?: string;
}

/** Live picture of a page, drawn and cached by the native side. */
export const PageThumb = ({ page, width, className }: PageThumbProps) => {
	const rev = usePageRev(page.id);
	const [uri, setUri] = useState<string>();
	const pixels = Math.round(PixelRatio.getPixelSizeForLayoutSize(width));
	// oxlint-disable-next-line rune/no-unreasoned-state-sync -- asks the native renderer for a file whenever the page changes
	useEffect(() => {
		let current = true;
		RuneInk.thumbnail(pageSpec(page), pixels).then(
			(next) => current && setUri(next),
			() => undefined,
		);
		return () => {
			current = false;
		};
	}, [page, pixels, rev]);
	return (
		<View
			className={cn("overflow-hidden rounded-md bg-white shadow-md", className)}
			style={{ width, height: (width * page.height) / page.width }}
		>
			<Image source={uri} contentFit="fill" className="size-full" />
		</View>
	);
};
