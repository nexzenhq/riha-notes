import { CloseIcon } from "@/components/ui/icons";
import { Pressable, ScrollView, useWindowDimensions } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { Icon } from "@/components/ui/styled";
import { cn } from "@/lib/cn";
import type { NoteDocument } from "@/types/library";

interface TabStripProps {
	documents: NoteDocument[];
	activeId: string;
	onSelect: (id: string) => void;
	onClose: (id: string) => void;
}

/** Open notes, one tap apart. */
export const TabStrip = ({ documents, activeId, onSelect, onClose }: TabStripProps) => {
	// A percentage width here goes stale when the tablet is turned.
	const { width } = useWindowDimensions();
	return (
		<ScrollView
			horizontal
			showsHorizontalScrollIndicator={false}
			className="grow-0 border-t border-border bg-screen"
			contentContainerStyle={{ minWidth: width }}
		>
			{documents.map(({ id, title }) => {
				const active = id === activeId;
				return (
					<Pressable
						key={id}
						accessibilityRole="tab"
						accessibilityLabel={title}
						accessibilityState={{ selected: active }}
						onPress={() => onSelect(id)}
						className={cn(
							"h-10 min-w-40 flex-1 flex-row items-center border-r border-border pr-3",
							active && "bg-bar",
						)}
					>
						<Pressable
							accessibilityRole="button"
							accessibilityLabel={`Close ${title}`}
							hitSlop={4}
							onPress={() => onClose(id)}
							className="size-10 items-center justify-center"
						>
							<Icon icon={CloseIcon} size={14} colorClassName="accent-muted" />
						</Pressable>
						<AppText
							variant="caption"
							tone={active ? "default" : "muted"}
							numberOfLines={1}
							className="flex-1 text-center font-sans-medium"
						>
							{title}
						</AppText>
					</Pressable>
				);
			})}
		</ScrollView>
	);
};
