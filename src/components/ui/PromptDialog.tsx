import { useState } from "react";
import { View } from "react-native";

import { Button } from "./Button";
import { Dialog } from "./Dialog";
import { TextField } from "./TextField";

interface PromptDialogProps {
	title: string;
	initial?: string;
	placeholder?: string;
	action: string;
	keyboard?: "default" | "number-pad";
	onSubmit: (text: string) => void;
	onClose: () => void;
}

/** Asks for one line of text. */
export const PromptDialog = ({
	title,
	initial = "",
	placeholder,
	action,
	keyboard = "default",
	onSubmit,
	onClose,
}: PromptDialogProps) => {
	const [text, setText] = useState(initial);
	const handleSubmit = () => {
		if (!text.trim()) return;
		onClose();
		onSubmit(text.trim());
	};
	return (
		<Dialog title={title} onClose={onClose}>
			<TextField
				autoFocus
				selectTextOnFocus
				value={text}
				placeholder={placeholder}
				keyboardType={keyboard}
				onChangeText={setText}
				onSubmitEditing={handleSubmit}
			/>
			<View className="flex-row justify-end gap-2">
				<Button label="Cancel" onPress={onClose} />
				<Button
					label={action}
					tone="primary"
					disabled={!text.trim()}
					onPress={handleSubmit}
				/>
			</View>
		</Dialog>
	);
};
