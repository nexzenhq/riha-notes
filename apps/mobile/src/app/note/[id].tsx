import * as Clipboard from "expo-clipboard";
import { Redirect, useLocalSearchParams, useRouter } from "expo-router";
import { shareAsync } from "expo-sharing";
import { StatusBar } from "expo-status-bar";
import { useEffect, useMemo, useRef, useState } from "react";
import { BackHandler, Pressable, useColorScheme, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { AddPageMenu } from "@/components/editor/AddPageMenu";
import { MoreMenu } from "@/components/editor/MoreMenu";
import { NoteSearch } from "@/components/editor/NoteSearch";
import { PagesOverview } from "@/components/editor/PagesOverview";
import { SelectionMenu } from "@/components/editor/SelectionMenu";
import { ShareMenu } from "@/components/editor/ShareMenu";
import { TabStrip } from "@/components/editor/TabStrip";
import { ToolBar } from "@/components/editor/ToolBar";
import { TopBar } from "@/components/editor/TopBar";
import { ZoomWindowBar } from "@/components/editor/ZoomWindowBar";
import { ItemMenu } from "@/components/library/ItemMenu";
import { AppText } from "@/components/ui/AppText";
import { Button } from "@/components/ui/Button";
import { Dialog } from "@/components/ui/Dialog";
import type { Anchor } from "@/components/ui/Popover";
import { Segmented } from "@/components/ui/Segmented";
import { TextField } from "@/components/ui/TextField";
import { usePageTextSearch } from "@/hooks/usePageTextSearch";
import { cn } from "@/lib/cn";
import { toArgb } from "@/lib/color";
import { THEME_COLORS } from "@/lib/design-tokens";
import { isIpad, notOnIpadYet } from "@/lib/ipad";
import { LANGUAGES } from "@/lib/languages";
import { nextPage } from "@/lib/next-page";
import { pageSpec } from "@/lib/page-spec";
import { matchPage } from "@/lib/search";
import {
	type ImportedPicture,
	RihaInk,
	type RihaInkRef,
	RihaInkView,
	type SelectionEvent,
	type TextEditingEvent,
} from "@/modules/riha-ink";
import { pickPictures, takePhoto } from "@/services/files";
import { pageEdited } from "@/services/indexer";
import { deferOtaReload } from "@/lib/ota";
import {
	getDocument,
	insertPages,
	setLastPage,
	setLastPosition,
	touchDocument,
	updatePages,
	useLibraryStore,
} from "@/stores/library-store";
import { attempt, notify } from "@/stores/notice-store";
import { bumpPage } from "@/stores/page-revs-store";
import {
	closeTab,
	openTab,
	updateSettings,
	useSettingsStore,
} from "@/stores/settings-store";
import { selectTool, toolSpec, updateTool, useToolStore } from "@/stores/tool-store";
import type { NoteDocument } from "@/types/library";

const hexOf = (argb: number) => `#${(argb & 0xffffff).toString(16).padStart(6, "0")}`;

const NoteScreen = () => {
	const { id } = useLocalSearchParams<{ id: string }>();
	const document = useLibraryStore((state) => state.items[id]);
	if (document?.kind !== "document" || document.trashedAt !== null)
		return <Redirect href="/" />;
	return <Editor document={document} />;
};

const Editor = ({ document }: { document: NoteDocument }) => {
	const router = useRouter();
	const insets = useSafeAreaInsets();
	const params = useLocalSearchParams<{ page?: string; q?: string }>();
	const { id, pages } = document;
	const ink = useRef<RihaInkRef>(null);

	const { vertical, fingerMode, stylusSeen, languages, tabs, openTabs } =
		useSettingsStore();
	const toolState = useToolStore();
	const [reading, setReading] = useState(false);
	const [zoomWindow, setZoomWindow] = useState(false);
	/** Hides everything above the tools. */
	const [fullScreen, setFullScreen] = useState(false);
	const [overview, setOverview] = useState(false);
	const [query, setQuery] = useState<string | null>(params.q ?? null);
	const [current, setCurrent] = useState(document.lastPage);
	const [history, setHistory] = useState({ canUndo: false, canRedo: false });
	const [selection, setSelection] = useState<SelectionEvent>({ active: false });
	const [pasteAt, setPasteAt] = useState<{ x: number; y: number } | null>(null);
	const [converted, setConverted] = useState<string | null>(null);
	const [titleAnchor, setTitleAnchor] = useState<Anchor | null>(null);
	const [canvas, setCanvas] = useState({ width: 0, height: 0 });

	const accent = toArgb(
		THEME_COLORS[useColorScheme() === "dark" ? "dark" : "light"].accent,
	);
	const fingerDraws = fingerMode === "draw" || (fingerMode === "auto" && !stylusSeen);
	const specs = useMemo(() => pages.map(pageSpec), [pages]);
	const tool = useMemo(
		() => (reading ? ({ type: "hand" } as const) : toolSpec(toolState)),
		[reading, toolState],
	);
	const requested = params.page ? pages.findIndex((page) => page.id === params.page) : -1;
	const [initialPage] = useState(requested >= 0 ? requested : document.lastPage);
	const [initialPosition] = useState(
		requested >= 0 ? null : (document.lastPosition ?? null),
	);
	const found = usePageTextSearch(query ?? "");
	const matches = useMemo(() => {
		const lines = new Map(found.rows.map((row) => [row.pageId, row.lines]));
		return pages.flatMap(
			(page) => matchPage(page.id, lines.get(page.id) ?? [], found.query) ?? [],
		);
	}, [found.query, found.rows, pages]);
	const highlights = useMemo(
		() => matches.flatMap((match) => match.highlights),
		[matches],
	);
	const matchIndex = Math.max(
		0,
		matches.findIndex((match) => match.pageId === pages[current]?.id),
	);

	const items = useLibraryStore((state) => state.items);
	const tabNotes = openTabs.flatMap((tab) => {
		const item = items[tab];
		return item?.kind === "document" && item.trashedAt === null ? [item] : [];
	});

	// oxlint-disable-next-line riha/no-unreasoned-state-sync -- records the open note in persisted settings
	useEffect(() => {
		if (tabs) openTab(id);
	}, [id, tabs]);
	// oxlint-disable-next-line riha/no-unreasoned-state-sync -- frees native memory once the note is left, unless it stays open as a tab
	useEffect(
		() => () => {
			const settings = useSettingsStore.getState();
			if (settings.tabs && settings.openTabs.includes(id)) return;
			const pageIds = getDocument(id)?.pages.map((page) => page.id) ?? [];
			void RihaInk.closeDocument(id, pageIds);
		},
		[id],
	);
	// oxlint-disable-next-line riha/no-unreasoned-state-sync -- keeps background OTA reloads from wiping the open editor's undo stack
	useEffect(() => deferOtaReload(), []);
	// oxlint-disable-next-line riha/no-unreasoned-state-sync -- Android's back button is outside React
	useEffect(() => {
		if (!overview && !fullScreen) return;
		const handler = BackHandler.addEventListener("hardwareBackPress", () => {
			setOverview(false);
			setFullScreen(false);
			return true;
		});
		return () => handler.remove();
	}, [overview, fullScreen]);

	const goTo = (index: number) => {
		setOverview(false);
		void ink.current?.goToPage(index, true);
	};
	// New pages reach the native view on the next render, so wait a beat before going there.
	const goToNew = (index: number) => setTimeout(() => goTo(index), 80);
	const stepMatch = (direction: 1 | -1) => {
		const onMatch = matches[matchIndex]?.pageId === pages[current]?.id;
		const next = onMatch
			? (matchIndex + direction + matches.length) % matches.length
			: matchIndex;
		const index = pages.findIndex((page) => page.id === matches[next]?.pageId);
		if (index >= 0) goTo(index);
	};
	// oxlint-disable-next-line riha/no-unreasoned-state-sync -- scrolls the native view to the first match of a new search
	useEffect(() => {
		if (matches.length === 0) return;
		if (matches.some((match) => match.pageId === pages[current]?.id)) return;
		const index = pages.findIndex((page) => page.id === matches[0]?.pageId);
		if (index >= 0) void ink.current?.goToPage(index, true);
		// oxlint-disable-next-line react-hooks/exhaustive-deps -- only a new result may move the page
	}, [found.rows]);
	const toggleBookmark = () => {
		const page = pages[current];
		if (page) updatePages(id, [page.id], { bookmarked: !page.bookmarked });
	};
	const switchTo = (tab: string) => {
		if (tab !== id) router.replace({ pathname: "/note/[id]", params: { id: tab } });
	};
	const handleCloseTab = (tab: string) => {
		const others = tabNotes.filter((other) => other.id !== tab);
		if (tab === id) {
			const next = others.at(-1);
			if (next) switchTo(next.id);
			else router.back();
		} else void RihaInk.closeDocument(tab, []);
		closeTab(tab);
	};
	const placePicture = async (picture: ImportedPicture | null | undefined) => {
		if (!picture) return;
		selectTool("picture");
		await ink.current?.insertPicture(picture.file, picture.width, picture.height);
	};
	const handleTextEditing = (event: TextEditingEvent) => {
		// Opening an existing box loads its style into the toolbar.
		if (!event.active) return;
		updateTool("text", {
			color: hexOf(event.color),
			size: event.fontSize,
			font: event.font,
			bold: event.bold,
			italic: event.italic,
			align: event.align,
			background: event.background === 0 ? null : hexOf(event.background),
		});
	};
	/** The recognizer cannot tell languages apart, so it starts with the one used last. */
	const handleConvert = (language = languages[0] ?? "en-US") =>
		void attempt(async () => {
			// Opens the empty dialog on iPad, to try its design before reading works there.
			if (isIpad) return setConverted("");
			const text = await ink.current?.readSelection(language);
			// Even without a result, so another language can be tried.
			if (text || languages.length > 1) setConverted(text ?? "");
			else notify("No handwriting could be read here");
		});

	return (
		<View
			className={cn("flex-1", fullScreen ? "bg-bar" : "bg-nav")}
			style={{ paddingTop: insets.top }}
		>
			<StatusBar style={overview ? "auto" : "light"} hidden={fullScreen} />
			{!fullScreen && (
				<TopBar
					title={document.title}
					position={`${current + 1} of ${pages.length}`}
					bookmarked={pages[current]?.bookmarked ?? false}
					reading={reading}
					onBack={() => (router.canGoBack() ? router.back() : router.replace("/"))}
					onOverview={() => setOverview(true)}
					onSearch={() => setQuery(query === null ? "" : null)}
					onBookmark={toggleBookmark}
					onTitle={setTitleAnchor}
					onReading={() => {
						setReading(!reading);
						setZoomWindow(false);
					}}
					shareMenu={<ShareMenu document={document} current={current} />}
					addMenu={
						<AddPageMenu document={document} current={current} onAdded={goToNew} />
					}
					moreMenu={
						<MoreMenu
							document={document}
							current={current}
							fingerDraws={fingerDraws}
							onGoTo={goTo}
							onClearPage={() => void ink.current?.clearPage(false)}
							onSearch={() => setQuery("")}
							onBookmark={toggleBookmark}
						/>
					}
				/>
			)}
			{tabs && tabNotes.length > 1 && !reading && !fullScreen && (
				<TabStrip
					documents={tabNotes}
					activeId={id}
					onSelect={switchTo}
					onClose={handleCloseTab}
				/>
			)}
			{!reading && (
				<ToolBar
					fullScreen={fullScreen}
					onFullScreen={() => setFullScreen(!fullScreen)}
					zoomWindow={zoomWindow}
					onZoomWindow={() => setZoomWindow(!zoomWindow)}
					canUndo={history.canUndo}
					canRedo={history.canRedo}
					onUndo={() => void ink.current?.undo()}
					onRedo={() => void ink.current?.redo()}
					onPicture={() =>
						void attempt(async () => placePicture((await pickPictures(false))[0]))
					}
					onCamera={() => void attempt(async () => placePicture(await takePhoto()))}
					onClearPage={() => void ink.current?.clearPage(false)}
					onElement={(element) =>
						void attempt(async () => {
							notOnIpadYet("Placing elements");
							await ink.current?.insertElement(element);
						})
					}
				/>
			)}
			{query !== null && (
				<NoteSearch
					query={query}
					total={matches.length}
					position={matchIndex}
					onChange={setQuery}
					onStep={stepMatch}
					onClose={() => setQuery(null)}
				/>
			)}
			<View
				className="flex-1 overflow-hidden border-t border-border bg-canvas"
				onLayout={({ nativeEvent: { layout } }) =>
					setCanvas({ width: layout.width, height: layout.height })
				}
			>
				<RihaInkView
					ref={ink}
					style={{ flex: 1 }}
					documentId={id}
					initialPage={initialPage}
					initialPosition={initialPosition}
					pages={specs}
					vertical={vertical}
					tool={tool}
					fingerDraws={fingerDraws}
					zoomWindow={zoomWindow}
					highlights={highlights}
					accent={accent}
					onHistoryChange={(event) => setHistory(event.nativeEvent)}
					onPageChange={({ nativeEvent: { index } }) => {
						setCurrent(index);
						setLastPage(id, index);
					}}
					onRest={({ nativeEvent: { page, x, y, zoom } }) =>
						setLastPosition(id, page, { x, y, zoom })
					}
					onPageSaved={({ nativeEvent }) => {
						bumpPage(nativeEvent.id);
						pageEdited(nativeEvent.id);
						touchDocument(id);
					}}
					onSelectionChange={({ nativeEvent }) => {
						setSelection(nativeEvent);
						setPasteAt(null);
					}}
					onEmptyTap={({ nativeEvent: { x, y, canPaste } }) =>
						setPasteAt(canPaste && !pasteAt ? { x, y } : null)
					}
					onPullPastEnd={() => {
						const latest = getDocument(id);
						if (!latest) return;
						const end = latest.pages.length;
						insertPages(id, end, [nextPage(latest, end - 1)]);
						goToNew(end);
					}}
					onToolFinished={() => {
						const { eraser, active, previous } = useToolStore.getState();
						if (active === "eraser" && eraser.returnToPen) selectTool(previous);
					}}
					onTextEditing={({ nativeEvent }) => handleTextEditing(nativeEvent)}
					onEraserToggle={() => {
						const { active, previous } = useToolStore.getState();
						selectTool(active === "eraser" ? previous : "eraser");
					}}
					onStylus={() => {
						if (!stylusSeen) updateSettings({ stylusSeen: true });
					}}
				/>
				{selection.active && (
					<SelectionMenu
						selection={selection}
						canvas={canvas}
						onAction={(action, color) =>
							void attempt(async () => {
								if (action === "resize") notOnIpadYet("Resizing");
								await ink.current?.selectionAction(action, color ?? null);
							})
						}
						onConvert={() => handleConvert()}
						onShare={() =>
							void attempt(async () => {
								notOnIpadYet("Sharing a selection");
								const uri = await ink.current?.shareSelection();
								if (uri) await shareAsync(uri, { mimeType: "image/png" });
							})
						}
						onSaveElement={() =>
							void attempt(async () => {
								notOnIpadYet("Saving elements");
								await ink.current?.saveSelectionAsElement();
								notify("Saved to Elements");
							})
						}
					/>
				)}
				{pasteAt && (
					<Pressable
						accessibilityRole="button"
						onPress={() => {
							void ink.current?.paste(pasteAt.x, pasteAt.y);
							setPasteAt(null);
						}}
						className="absolute h-11 justify-center rounded-xl bg-foreground px-4 shadow-xl"
						style={{
							left: Math.min(Math.max(8, pasteAt.x - 36), canvas.width - 84),
							top: Math.max(8, pasteAt.y - 56),
						}}
					>
						<AppText variant="callout" className="font-sans-medium text-screen">
							Paste
						</AppText>
					</Pressable>
				)}
				{zoomWindow && (
					<ZoomWindowBar
						canvasHeight={canvas.height}
						onStep={(direction) =>
							void attempt(async () => {
								notOnIpadYet("Moving the zoom window");
								await ink.current?.zoomWindowStep(direction);
							})
						}
						onClose={() => setZoomWindow(false)}
					/>
				)}
			</View>
			{overview && (
				<PagesOverview
					document={document}
					current={current}
					onOpen={goTo}
					onClose={() => setOverview(false)}
				/>
			)}
			{titleAnchor && (
				<ItemMenu
					item={document}
					anchor={titleAnchor}
					onClose={() => setTitleAnchor(null)}
				/>
			)}
			{converted !== null && (
				<Dialog title="Handwriting to text" onClose={() => setConverted(null)}>
					{languages.length > 1 && (
						<Segmented
							options={LANGUAGES.filter(({ tag }) => languages.includes(tag)).map(
								({ tag, label }) => ({ value: tag, label }),
							)}
							value={languages[0] ?? ""}
							onChange={(tag) => {
								updateSettings({
									languages: [tag, ...languages.filter((other) => other !== tag)],
								});
								handleConvert(tag);
							}}
						/>
					)}
					<TextField
						multiline
						value={converted}
						onChangeText={setConverted}
						className="max-h-72 min-h-28"
						placeholder="No handwriting could be read"
						accessibilityLabel="Converted text"
					/>
					<View className="flex-row justify-end gap-2">
						<Button
							label="Copy"
							onPress={() => {
								void Clipboard.setStringAsync(converted);
								setConverted(null);
								notify("Copied");
							}}
						/>
						<Button
							label="Add to page"
							tone="primary"
							onPress={() => {
								void attempt(async () => {
									notOnIpadYet("Adding text to the page");
									await ink.current?.insertText(converted);
								});
								setConverted(null);
							}}
						/>
					</View>
				</Dialog>
			)}
		</View>
	);
};

export default NoteScreen;
