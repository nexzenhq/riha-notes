import { View } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { Button } from "@/components/ui/Button";
import { Dialog } from "@/components/ui/Dialog";
import { useDriveStore } from "@/services/drive";
import {
	backUpFirst,
	cancelAsking,
	continueWithoutBackup,
	useUpdateStore,
} from "@/services/updates";
import { attempt } from "@/stores/notice-store";

/** Urges to back up before anything replaces the app without a copy of the notes. */
export const UpdateDialog = () => {
	const asking = useUpdateStore((state) => state.asking);
	const loggedIn = useDriveStore((state) => state.email !== null);
	if (!asking) return null;
	const automatic = asking.goal === "automatic";
	return (
		<Dialog
			title={asking.problem ? "The backup did not work" : "Back up your notes first"}
			onClose={cancelAsking}
		>
			<AppText tone="muted">
				{asking.problem ??
					(automatic
						? "With Google Drive set up, Riha Notes backs up before every update. Without it, your notes are only on this device if an update goes wrong."
						: "Your notes are only on this device. Set up the Google Drive backup so you have a copy if the update goes wrong.")}
			</AppText>
			<View className="gap-2">
				<Button
					tone="primary"
					label={loggedIn ? "Try the backup again" : "Set up Google Drive"}
					onPress={() => void attempt(backUpFirst)}
				/>
				<Button
					tone="danger"
					label={automatic ? "Turn on without backup" : "Update without backup"}
					onPress={() => void attempt(continueWithoutBackup)}
				/>
				<Button label="Cancel" onPress={cancelAsking} />
			</View>
		</Dialog>
	);
};
