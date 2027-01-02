import { useState } from "react";
import { Pressable, View } from "react-native";

import { FolderList } from "@/components/library/MoveDialog";
import { AppText } from "@/components/ui/AppText";
import {
	CopyIcon,
	HeartIcon,
	HeartOutlineIcon,
	MoveToFolderIcon,
	TrashIcon,
} from "@/components/ui/icons";
import { MenuHeading, MenuItem, MenuList } from "@/components/ui/MenuItem";
import { Icon } from "@/components/ui/styled";
import { TextField } from "@/components/ui/TextField";
import { LANGUAGES } from "@/lib/languages";
import { timeAgo } from "@/lib/time-ago";
import {
	duplicateItem,
	renameItem,
	toggleStar,
	trashItems,
	useLibraryStore,
} from "@/stores/library-store";
import { attempt, notify } from "@/stores/notice-store";
import { useSettingsStore } from "@/stores/settings-store";
import type { NoteDocument } from "@/types/library";

interface NoteDetailsProps {
	document: NoteDocument;
	current: number;
	onClose: () => void;
}

const Fact = ({ label, value }: { label: string; value: string }) => (
	<View className="min-h-[38px] flex-row items-center justify-between gap-4 px-5">
		<AppText tone="muted" className="text-base">
			{label}
		</AppText>
		<AppText numberOfLines={1} className="shrink text-base">
			{value}
		</AppText>
	</View>
);

/** Name, place and facts of the open note, for a popover. */
export const NoteDetails = ({ document, current, onClose }: NoteDetailsProps) => {
	const { id, title, pages, parentId, updatedAt, starred } = document;
	const [name, setName] = useState(title);
	const [openedAt] = useState(Date.now);
	const [moving, setMoving] = useState(false);
	const folder = useLibraryStore((state) => parentId && state.items[parentId]?.title);
	const languages = useSettingsStore((state) => state.languages);
	const run = (action: () => void) => () => {
		onClose();
		action();
	};

	if (moving)
		return (
			<View className="pb-2">
				<MenuHeading>Move to</MenuHeading>
				<FolderList ids={[id]} onClose={onClose} />
			</View>
		);
	return (
		<View className="pt-3.5 pb-1.5">
			<TextField
				accessibilityLabel="Name of the note"
				className="mx-3 mb-2.5 rounded-lg font-sans-semibold"
				selectTextOnFocus
				value={name}
				// Saved while typing, as closing the popover gives no last chance to.
				onChangeText={(text) => {
					setName(text);
					if (text.trim()) renameItem(id, text);
				}}
			/>
			<MenuList>
				<Fact label="Location" value={folder || "Documents"} />
				<Fact label="Last edit" value={timeAgo(updatedAt, openedAt)} />
				<Fact label="Pages" value={`${current + 1} of ${pages.length}`} />
				<Fact
					label="Languages"
					value={LANGUAGES.filter(({ tag }) => languages.includes(tag))
						.map(({ label, detail }) => detail ?? label)
						.join(", ")}
				/>
			</MenuList>
			<Pressable
				accessibilityRole="button"
				onPress={() => setMoving(true)}
				className="mx-3 mt-2.5 mb-1.5 min-h-11 flex-row items-center justify-center gap-2 rounded-lg bg-accent-soft active:opacity-70"
			>
				<Icon icon={MoveToFolderIcon} colorClassName="accent-foreground" />
				<AppText variant="callout" className="font-sans-semibold">
					Move to different folder
				</AppText>
			</Pressable>
			<MenuList>
				<MenuItem
					icon={starred ? HeartIcon : HeartOutlineIcon}
					label={starred ? "Remove from favourites" : "Add to favourites"}
					onPress={run(() => toggleStar(id))}
				/>
				<MenuItem
					icon={CopyIcon}
					label="Duplicate"
					onPress={run(
						() =>
							void attempt(async () => {
								await duplicateItem(id);
								notify("Duplicated");
							}),
					)}
				/>
				<MenuItem
					icon={TrashIcon}
					danger
					label="Move note to trash"
					onPress={run(() => trashItems([id]))}
				/>
			</MenuList>
		</View>
	);
};
