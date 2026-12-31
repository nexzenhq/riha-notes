import { Download, FileDown, Image, Share } from "lucide-react-native";

import { MenuItem } from "@/components/ui/MenuItem";
import { PopoverButton } from "@/components/ui/PopoverButton";
import { isIpad } from "@/lib/ipad";
import { savePdf, sharePdf, sharePicture } from "@/services/files";
import { attempt, notify } from "@/stores/notice-store";
import type { NoteDocument } from "@/types/library";

interface ShareMenuProps {
	document: NoteDocument;
	current: number;
}

/** The export choices, also listed under "More" on narrow screens. */
export const ShareItems = ({
	document,
	current,
	close,
}: ShareMenuProps & { close: () => void }) => {
	const page = document.pages[current];
	const run = (task: () => Promise<void>) => () => {
		close();
		notify("Preparing");
		void attempt(task);
	};
	return (
		<>
			<MenuItem
				icon={FileDown}
				label="Export all as PDF"
				onPress={run(() => sharePdf(document))}
			/>
			<MenuItem
				icon={Download}
				label={`Save all as PDF to ${isIpad ? "Files" : "Downloads"}`}
				onPress={run(async () => {
					await savePdf(document);
					// The iPad shows the folder itself, and closing that is not a save.
					if (!isIpad) notify("Saved to Downloads");
				})}
			/>
			{page && (
				<>
					<MenuItem
						icon={FileDown}
						label="Export this page as PDF"
						onPress={run(() => sharePdf(document, [page]))}
					/>
					<MenuItem
						icon={Image}
						label="Export this page as a picture"
						onPress={run(() => sharePicture(page, `${document.title} ${current + 1}`))}
					/>
				</>
			)}
		</>
	);
};

export const ShareMenu = (props: ShareMenuProps) => (
	<PopoverButton icon={Share} label="Share" tone="nav" size={20} width={290}>
		{(close) => <ShareItems {...props} close={close} />}
	</PopoverButton>
);
