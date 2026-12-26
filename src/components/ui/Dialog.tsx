import type { ReactNode } from "react";
import { KeyboardAvoidingView, Modal, Pressable, View } from "react-native";

import { AppText } from "./AppText";

interface DialogProps {
	title: string;
	onClose: () => void;
	children: ReactNode;
}

/** Centred card over a dimmed screen. Mount it only while open. */
export const Dialog = ({ title, onClose, children }: DialogProps) => (
	<Modal
		transparent
		animationType="fade"
		statusBarTranslucent
		navigationBarTranslucent
		supportedOrientations={["portrait", "landscape"]}
		onRequestClose={onClose}
	>
		<KeyboardAvoidingView behavior="padding" className="flex-1">
			<View className="flex-1 items-center justify-center bg-scrim p-6">
				<Pressable
					accessibilityLabel="Close"
					className="absolute inset-0"
					onPress={onClose}
				/>
				<View className="w-full max-w-md gap-4 rounded-3xl bg-card p-5">
					<AppText variant="headline">{title}</AppText>
					{children}
				</View>
			</View>
		</KeyboardAvoidingView>
	</Modal>
);
