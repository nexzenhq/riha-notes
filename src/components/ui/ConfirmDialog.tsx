import { View } from "react-native";

import { AppText } from "./AppText";
import { Button } from "./Button";
import { Dialog } from "./Dialog";

interface ConfirmDialogProps {
	title: string;
	message: string;
	action: string;
	onConfirm: () => void;
	onClose: () => void;
}

export const ConfirmDialog = ({
	title,
	message,
	action,
	onConfirm,
	onClose,
}: ConfirmDialogProps) => (
	<Dialog title={title} onClose={onClose}>
		<AppText tone="muted">{message}</AppText>
		<View className="flex-row justify-end gap-2">
			<Button label="Cancel" onPress={onClose} />
			<Button
				label={action}
				tone="danger"
				onPress={() => {
					onClose();
					onConfirm();
				}}
			/>
		</View>
	</Dialog>
);
