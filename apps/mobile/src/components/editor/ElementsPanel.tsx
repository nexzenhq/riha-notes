import { useEffect, useState } from "react";
import { Pressable, View } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { MenuHeading } from "@/components/ui/MenuItem";
import { Image } from "@/components/ui/styled";
import { RihaInk } from "@/modules/riha-ink";
import { attempt } from "@/stores/notice-store";

interface ElementsPanelProps {
	onPick: (id: string) => void;
}

type Element = Awaited<ReturnType<typeof RihaInk.listElements>>[number];

/** Stickers: the ones made with the lasso, then a small starter set. */
export const ElementsPanel = ({ onPick }: ElementsPanelProps) => {
	const [elements, setElements] = useState<Element[]>([]);
	const reload = () =>
		attempt(RihaInk.listElements).then((next) => next && setElements(next));
	// oxlint-disable-next-line riha/no-unreasoned-state-sync -- element files live in native storage
	useEffect(() => void reload(), []);

	const grid = (items: Element[]) => (
		<View className="flex-row flex-wrap gap-2 px-4 pb-3">
			{items.map(({ id, preview, mine }) => (
				<Pressable
					key={id}
					accessibilityRole="button"
					accessibilityLabel={mine ? "Your element" : id.replace("-", " ")}
					accessibilityHint={mine ? "Hold to delete" : undefined}
					onPress={() => onPick(id)}
					onLongPress={
						mine ? () => void RihaInk.deleteElement(id).then(reload) : undefined
					}
					className="size-[68px] items-center justify-center rounded-xl bg-white p-2 active:opacity-70"
				>
					<Image source={preview} contentFit="contain" className="size-full" />
				</Pressable>
			))}
		</View>
	);
	const mine = elements.filter((element) => element.mine);
	return (
		<View className="pb-1">
			<MenuHeading>Yours</MenuHeading>
			{mine.length > 0 ? (
				grid(mine)
			) : (
				<AppText variant="caption" tone="muted" className="px-4 pb-2">
					Lasso a drawing and choose “Save as element” to reuse it.
				</AppText>
			)}
			<MenuHeading>Basics</MenuHeading>
			{grid(elements.filter((element) => !element.mine))}
		</View>
	);
};
