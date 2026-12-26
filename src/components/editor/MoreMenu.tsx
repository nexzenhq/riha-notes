import {
	Bookmark,
	Ellipsis,
	Eraser,
	Hash,
	LayoutTemplate,
	MoveVertical,
	Pointer,
	Search,
	Trash2,
} from "lucide-react-native";
import { useState } from "react";
import { ScrollView, useWindowDimensions } from "react-native";

import { PaperPicker } from "@/components/library/PaperPicker";
import { ConfirmDialog } from "@/components/ui/ConfirmDialog";
import { Dialog } from "@/components/ui/Dialog";
import { MenuDivider, MenuItem } from "@/components/ui/MenuItem";
import { PopoverButton } from "@/components/ui/PopoverButton";
import { PromptDialog } from "@/components/ui/PromptDialog";
import { PAPER_COLORS } from "@/lib/design-tokens";
import { DEFAULT_PAPER } from "@/lib/papers";
import { deletePages, updatePages } from "@/stores/library-store";
import { updateSettings, useSettingsStore } from "@/stores/settings-store";
import type { NoteDocument } from "@/types/library";

import { ShareItems } from "./ShareMenu";

interface MoreMenuProps {
	document: NoteDocument;
	current: number;
	fingerDraws: boolean;
	onGoTo: (index: number) => void;
	onClearPage: () => void;
	onSearch: () => void;
	onBookmark: () => void;
}

/** Everything about the current page and note that does not need its own button. */
export const MoreMenu = ({
	document,
	current,
	fingerDraws,
	onGoTo,
	onClearPage,
	onSearch,
	onBookmark,
}: MoreMenuProps) => {
	const vertical = useSettingsStore((state) => state.vertical);
	const [dialog, setDialog] = useState<"goto" | "paper" | "clear" | "delete" | null>(
		null,
	);
	const narrow = useWindowDimensions().width < 700;
	const page = document.pages[current];
	const closeDialog = () => setDialog(null);
	return (
		<>
			<PopoverButton icon={Ellipsis} label="More" tone="nav" width={290}>
				{(close) => {
					const run = (action: () => void) => () => {
						close();
						action();
					};
					return (
						<>
							{narrow && (
								<>
									<MenuItem
										icon={Search}
										label="Search in this note"
										onPress={run(onSearch)}
									/>
									<MenuItem
										icon={Bookmark}
										label={page?.bookmarked ? "Remove bookmark" : "Bookmark this page"}
										onPress={run(onBookmark)}
									/>
									<MenuDivider />
									<ShareItems document={document} current={current} close={close} />
									<MenuDivider />
								</>
							)}
							<MenuItem
								icon={MoveVertical}
								label="Vertical scrolling"
								checked={vertical}
								onPress={run(() => updateSettings({ vertical: !vertical }))}
							/>
							<MenuItem
								icon={Pointer}
								label="Draw with a finger"
								checked={fingerDraws}
								onPress={run(() =>
									updateSettings({ fingerMode: fingerDraws ? "scroll" : "draw" }),
								)}
							/>
							<MenuDivider />
							<MenuItem
								icon={Hash}
								label="Go to page"
								onPress={run(() => setDialog("goto"))}
							/>
							{!page?.file && (
								<MenuItem
									icon={LayoutTemplate}
									label="Change paper"
									onPress={run(() => setDialog("paper"))}
								/>
							)}
							<MenuItem
								icon={Eraser}
								label="Clear page"
								onPress={run(() => setDialog("clear"))}
							/>
							<MenuItem
								icon={Trash2}
								danger
								label="Delete page"
								onPress={run(() => setDialog("delete"))}
							/>
						</>
					);
				}}
			</PopoverButton>
			{dialog === "goto" && (
				<PromptDialog
					title={`Go to page (1 to ${document.pages.length})`}
					action="Go"
					keyboard="number-pad"
					onSubmit={(text) => {
						const index = Number.parseInt(text, 10) - 1;
						if (index >= 0) onGoTo(Math.min(index, document.pages.length - 1));
					}}
					onClose={closeDialog}
				/>
			)}
			{dialog === "paper" && page && (
				<Dialog title="Change paper" onClose={closeDialog}>
					<ScrollView className="max-h-96">
						<PaperPicker
							thumb={72}
							value={DEFAULT_PAPER}
							onChange={({ paper }) => {
								// Covers carry a cover colour, which would make odd writing paper.
								const color = page.paper.startsWith("cover-")
									? PAPER_COLORS.white
									: page.color;
								updatePages(document.id, [page.id], { paper, color });
								closeDialog();
							}}
						/>
					</ScrollView>
				</Dialog>
			)}
			{dialog === "clear" && (
				<ConfirmDialog
					title="Clear this page?"
					message="Removes everything you added to the page. You can undo it."
					action="Clear"
					onConfirm={onClearPage}
					onClose={closeDialog}
				/>
			)}
			{dialog === "delete" && page && (
				<ConfirmDialog
					title="Delete this page?"
					message="The page and everything on it will be gone for good."
					action="Delete"
					onConfirm={() => deletePages(document.id, [page.id])}
					onClose={closeDialog}
				/>
			)}
		</>
	);
};
