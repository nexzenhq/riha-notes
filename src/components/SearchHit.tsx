import { Pressable, View } from "react-native";

import type { Page } from "@/types/library";

import { PageThumb } from "./PageThumb";
import { AppText } from "./ui/AppText";

interface SearchHitProps {
	page: Page;
	title: string;
	snippet: string;
	onPress: () => void;
}

export const SearchHit = ({ page, title, snippet, onPress }: SearchHitProps) => (
	<Pressable
		accessibilityRole="button"
		onPress={onPress}
		className="flex-row items-center gap-4 px-4 py-2.5 active:bg-raised"
	>
		<PageThumb page={page} width={44} className="rounded-sm" />
		<View className="flex-1">
			<AppText numberOfLines={1} className="font-sans-medium">
				{title}
			</AppText>
			<AppText variant="caption" tone="muted" numberOfLines={2}>
				{snippet}
			</AppText>
		</View>
	</Pressable>
);
