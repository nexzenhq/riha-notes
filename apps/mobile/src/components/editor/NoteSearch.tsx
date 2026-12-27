import { ChevronDown, ChevronUp, X } from "lucide-react-native";
import { View } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { IconButton } from "@/components/ui/IconButton";
import { TextField } from "@/components/ui/TextField";

interface NoteSearchProps {
	query: string;
	/** Pages with matches, and which of them is showing. */
	total: number;
	position: number;
	onChange: (query: string) => void;
	onStep: (direction: 1 | -1) => void;
	onClose: () => void;
}

/** Find in this note: handwriting, typed text and PDF text. */
export const NoteSearch = ({
	query,
	total,
	position,
	onChange,
	onStep,
	onClose,
}: NoteSearchProps) => (
	<View className="flex-row items-center gap-1 border-t border-border bg-bar px-2 py-1.5">
		<TextField
			autoFocus={query === ""}
			className="flex-1"
			value={query}
			onChangeText={onChange}
			placeholder="Search in this note"
			autoCorrect={false}
			returnKeyType="search"
			onSubmitEditing={() => onStep(1)}
		/>
		{query.trim() !== "" && (
			<AppText variant="caption" tone="muted" className="px-2">
				{total === 0 ? "No matches" : `${position + 1} of ${total} pages`}
			</AppText>
		)}
		<IconButton
			icon={ChevronUp}
			label="Previous match"
			disabled={total === 0}
			onPress={() => onStep(-1)}
		/>
		<IconButton
			icon={ChevronDown}
			label="Next match"
			disabled={total === 0}
			onPress={() => onStep(1)}
		/>
		<IconButton icon={X} label="Close search" onPress={onClose} />
	</View>
);
