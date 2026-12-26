import { Pressable, View } from "react-native";

import { PageThumb } from "@/components/PageThumb";
import { AppText } from "@/components/ui/AppText";
import { cn } from "@/lib/cn";
import { pageFromPaper, type PaperChoice, PAPERS } from "@/lib/papers";

interface PaperPickerProps {
	value: PaperChoice;
	onChange: (choice: PaperChoice) => void;
	thumb?: number;
}

/** Template previews drawn with the real paper, colour, size and orientation. */
export const PaperPicker = ({ value, onChange, thumb = 84 }: PaperPickerProps) => (
	<View className="flex-row flex-wrap gap-4">
		{PAPERS.map(({ id, label }) => {
			const selected = id === value.paper;
			const look = pageFromPaper({ ...value, paper: id });
			return (
				<Pressable
					key={id}
					accessibilityRole="radio"
					accessibilityLabel={label}
					accessibilityState={{ checked: selected }}
					onPress={() => onChange({ ...value, paper: id })}
					className="items-center gap-1.5"
					style={{ width: thumb + 8 }}
				>
					<View
						className={cn(
							"rounded-lg border-2 p-0.5",
							selected ? "border-accent" : "border-transparent",
						)}
					>
						<PageThumb
							page={{ ...look, id: `paper-${id}`, bookmarked: false }}
							width={thumb}
						/>
					</View>
					<AppText
						variant="label"
						tone={selected ? "accent" : "muted"}
						className="text-center"
					>
						{label}
					</AppText>
				</Pressable>
			);
		})}
	</View>
);
