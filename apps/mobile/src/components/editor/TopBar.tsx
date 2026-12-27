import {
	Bookmark,
	ChevronDown,
	ChevronLeft,
	LayoutGrid,
	PencilLine,
	PencilOff,
	Redo2,
	Search,
	Undo2,
} from "lucide-react-native";
import type { ReactNode } from "react";
import { Pressable, useWindowDimensions, View } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { IconButton } from "@/components/ui/IconButton";
import { type Anchor, measure } from "@/components/ui/Popover";
import { Icon } from "@/components/ui/styled";

interface TopBarProps {
	title: string;
	position: string;
	bookmarked: boolean;
	reading: boolean;
	canUndo: boolean;
	canRedo: boolean;
	onBack: () => void;
	onOverview: () => void;
	onSearch: () => void;
	onBookmark: () => void;
	onTitle: (anchor: Anchor) => void;
	onUndo: () => void;
	onRedo: () => void;
	onReading: () => void;
	/** Menus, placed where GoodNotes 5 has them: share on the left, add page and more on the right. */
	shareMenu: ReactNode;
	addMenu: ReactNode;
	moreMenu: ReactNode;
}

/** Navigation on the left, title in the middle, editing on the right. */
export const TopBar = (props: TopBarProps) => {
	const wide = useWindowDimensions().width >= 700;
	return (
		<View className="h-12 flex-row items-center bg-nav px-1">
			{/* The buttons keep their size and share the space left over, so a long title is what gives way. */}
			<View className="shrink-0 grow flex-row">
				<IconButton
					icon={ChevronLeft}
					label="Back to documents"
					tone="nav"
					onPress={props.onBack}
				/>
				<IconButton
					icon={LayoutGrid}
					label="All pages"
					tone="nav"
					size={20}
					onPress={props.onOverview}
				/>
				{wide && (
					<>
						<IconButton
							icon={Search}
							label="Search in this note"
							tone="nav"
							size={20}
							onPress={props.onSearch}
						/>
						<IconButton
							icon={Bookmark}
							label={props.bookmarked ? "Remove bookmark" : "Bookmark this page"}
							tone="nav"
							size={20}
							filled={props.bookmarked}
							onPress={props.onBookmark}
						/>
						{props.shareMenu}
					</>
				)}
			</View>
			<Pressable
				accessibilityRole="button"
				accessibilityLabel={`${props.title}, ${props.position}`}
				onPress={(event) => measure(event, props.onTitle)}
				className="min-h-11 shrink items-center justify-center px-2"
			>
				<View className="flex-row items-center gap-1">
					<AppText
						variant="callout"
						numberOfLines={1}
						className="shrink font-sans-semibold text-nav-foreground"
					>
						{props.title}
					</AppText>
					<Icon icon={ChevronDown} size={14} colorClassName="accent-nav-foreground" />
				</View>
				<AppText variant="label" className="text-nav-foreground opacity-70">
					{props.position}
				</AppText>
			</Pressable>
			<View className="shrink-0 grow flex-row justify-end">
				<IconButton
					icon={Undo2}
					label="Undo"
					tone="nav"
					size={20}
					disabled={!props.canUndo}
					onPress={props.onUndo}
				/>
				{(wide || props.canRedo) && (
					<IconButton
						icon={Redo2}
						label="Redo"
						tone="nav"
						size={20}
						disabled={!props.canRedo}
						onPress={props.onRedo}
					/>
				)}
				{props.addMenu}
				<IconButton
					icon={props.reading ? PencilLine : PencilOff}
					label={props.reading ? "Start writing" : "Read only"}
					tone="nav"
					size={20}
					selected={props.reading}
					onPress={props.onReading}
				/>
				{props.moreMenu}
			</View>
		</View>
	);
};
