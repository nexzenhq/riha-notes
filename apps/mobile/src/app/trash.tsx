import {
	ArchiveUpIcon,
	ArrowLeftIcon,
	FileTextIcon,
	FolderWithFilesIcon,
	TrashIcon,
} from "@/components/ui/icons";
import { useRouter } from "expo-router";
import { useState } from "react";
import { ScrollView, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { AppText } from "@/components/ui/AppText";
import { Button } from "@/components/ui/Button";
import { ConfirmDialog } from "@/components/ui/ConfirmDialog";
import { IconButton } from "@/components/ui/IconButton";
import { Icon } from "@/components/ui/styled";
import { WindowControlsSpace } from "@/components/ui/WindowControlsSpace";
import { deleteForever, restoreItem, useLibraryStore } from "@/stores/library-store";

const TrashScreen = () => {
	const router = useRouter();
	const insets = useSafeAreaInsets();
	const items = useLibraryStore((state) => state.items);
	const [doomed, setDoomed] = useState<string[] | null>(null);
	const trashed = Object.values(items)
		.filter((item) => item.trashedAt !== null)
		.sort((a, b) => (b.trashedAt ?? 0) - (a.trashedAt ?? 0));
	return (
		<View className="flex-1 bg-screen" style={{ paddingTop: insets.top }}>
			<View className="flex-row items-center border-b border-border px-2 pb-1">
				<WindowControlsSpace />
				<IconButton
					icon={ArrowLeftIcon}
					label="Back"
					tone="accent"
					onPress={() => router.back()}
				/>
				<AppText variant="headline" className="flex-1 px-2">
					Trash
				</AppText>
				{trashed.length > 0 && (
					<Button
						label="Empty"
						tone="danger"
						className="mr-2"
						onPress={() => setDoomed(trashed.map((item) => item.id))}
					/>
				)}
			</View>
			<ScrollView contentContainerClassName="w-full max-w-2xl self-center p-4">
				{trashed.length === 0 && (
					<AppText tone="muted" className="py-20 text-center">
						Nothing here. Deleted notes and pages wait in the trash until you empty it.
					</AppText>
				)}
				{trashed.map((item) => (
					<View
						key={item.id}
						className="min-h-14 flex-row items-center gap-3 border-b border-border"
					>
						<Icon
							icon={item.kind === "folder" ? FolderWithFilesIcon : FileTextIcon}
							colorClassName="accent-muted"
						/>
						<AppText numberOfLines={1} className="flex-1">
							{item.title}
						</AppText>
						<IconButton
							icon={ArchiveUpIcon}
							label={`Restore ${item.title}`}
							onPress={() => restoreItem(item.id)}
						/>
						<IconButton
							icon={TrashIcon}
							label={`Delete ${item.title} forever`}
							onPress={() => setDoomed([item.id])}
						/>
					</View>
				))}
			</ScrollView>
			{doomed && (
				<ConfirmDialog
					title="Delete forever?"
					message="This cannot be undone."
					action="Delete"
					onConfirm={() => deleteForever(doomed)}
					onClose={() => setDoomed(null)}
				/>
			)}
		</View>
	);
};

export default TrashScreen;
