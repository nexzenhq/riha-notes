import { Pressable, View } from "react-native";

import { cn } from "@/lib/cn";

import { AppText } from "./AppText";

interface SegmentedProps<T extends string> {
	options: readonly { value: T; label: string }[];
	value: T;
	onChange: (value: T) => void;
	className?: string;
}

export const Segmented = <T extends string>({
	options,
	value,
	onChange,
	className,
}: SegmentedProps<T>) => (
	<View
		accessibilityRole="radiogroup"
		className={cn("flex-row rounded-xl bg-raised p-1", className)}
	>
		{options.map((option) => {
			const selected = option.value === value;
			return (
				<Pressable
					key={option.value}
					accessibilityRole="radio"
					accessibilityState={{ checked: selected }}
					onPress={() => onChange(option.value)}
					className={cn(
						"min-h-9 flex-1 items-center justify-center rounded-lg px-1",
						selected && "bg-card",
					)}
				>
					<AppText
						variant="caption"
						tone={selected ? "default" : "muted"}
						numberOfLines={1}
						className="font-sans-medium"
					>
						{option.label}
					</AppText>
				</Pressable>
			);
		})}
	</View>
);
