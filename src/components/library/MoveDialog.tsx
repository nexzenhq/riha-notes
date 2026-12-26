import { Folder as FolderIcon, House } from "lucide-react-native";
import { ScrollView } from "react-native";

import { Button } from "@/components/ui/Button";
import { Dialog } from "@/components/ui/Dialog";
import { MenuItem } from "@/components/ui/MenuItem";
import { moveItems, useLibraryStore } from "@/stores/library-store";
import type { Folder } from "@/types/library";

interface MoveDialogProps {
	ids: string[];
	onClose: () => void;
}

/** Folder picker. Folders being moved, and anything inside them, are left out. */
export const MoveDialog = ({ ids, onClose }: MoveDialogProps) => {
	const items = useLibraryStore((state) => state.items);
	const folders = Object.values(items).filter(
		(item): item is Folder => item.kind === "folder" && item.trashedAt === null,
	);
	const rows: { folder: Folder; path: string }[] = [];
	const walk = (parentId: string | null, path: string) => {
		for (const folder of folders
			.filter((inner) => inner.parentId === parentId && !ids.includes(inner.id))
			.sort((a, b) => a.title.localeCompare(b.title))) {
			rows.push({ folder, path });
			walk(folder.id, path ? `${path} / ${folder.title}` : folder.title);
		}
	};
	walk(null, "");
	const choose = (parentId: string | null) => () => {
		moveItems(ids, parentId);
		onClose();
	};
	return (
		<Dialog title="Move to" onClose={onClose}>
			<ScrollView className="-mx-5 max-h-96">
				<MenuItem icon={House} label="Documents" onPress={choose(null)} />
				{rows.map(({ folder, path }) => (
					<MenuItem
						key={folder.id}
						icon={FolderIcon}
						label={folder.title}
						detail={path || undefined}
						onPress={choose(folder.id)}
					/>
				))}
			</ScrollView>
			<Button label="Cancel" onPress={onClose} />
		</Dialog>
	);
};
