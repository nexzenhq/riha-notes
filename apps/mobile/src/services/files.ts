import { getDocumentAsync } from "expo-document-picker";
import {
	launchCameraAsync,
	launchImageLibraryAsync,
	requestCameraPermissionsAsync,
} from "expo-image-picker";
import { shareAsync } from "expo-sharing";

import { PAPER_COLORS } from "@/lib/design-tokens";
import { notOnIpadYet } from "@/lib/ipad";
import { withOtaDeferred } from "@/lib/ota";
import { pageSpec } from "@/lib/page-spec";
import { type ImportedPicture, RihaInk } from "@/modules/riha-ink";
import {
	createDocument,
	mergeBackup,
	type NewPage,
	useLibraryStore,
} from "@/stores/library-store";
import type { NoteDocument, Page } from "@/types/library";

import { indexNewPages } from "./indexer";

/** Longest side of an imported picture page, in points. Close to A4. */
const PICTURE_PAGE = 842;

export const pdfPages = async (
	uri: string,
): Promise<{ title: string; pages: NewPage[] }> => {
	const pdf = await RihaInk.importPdf(uri);
	const chapters = new Map(pdf.outline.map(({ page, title }) => [page, title]));
	const pages = pdf.pages.map(({ width, height }, filePage): NewPage => ({
		width,
		height,
		paper: "blank",
		color: PAPER_COLORS.white,
		file: pdf.file,
		filePage,
		outline: chapters.get(filePage),
	}));
	indexNewPages();
	return { title: pdf.title, pages };
};

export const picturePage = ({ file, width, height }: ImportedPicture): NewPage => {
	const scale = PICTURE_PAGE / Math.max(width, height);
	indexNewPages();
	return {
		width: Math.round(width * scale),
		height: Math.round(height * scale),
		paper: "blank",
		color: PAPER_COLORS.white,
		file,
	};
};

export const importPdfDocument = async (uri: string, parentId: string | null) =>
	withOtaDeferred(async () => {
		const { title, pages } = await pdfPages(uri);
		return createDocument(title, parentId, pages);
	});

/** Null when the picker was cancelled. */
export const pickPdfs = async () => {
	notOnIpadYet("PDF import");
	const result = await withOtaDeferred(() =>
		getDocumentAsync({
			type: "application/pdf",
			multiple: true,
			// A cached copy would lose the file's name, which becomes the title.
			copyToCacheDirectory: false,
		}),
	);
	return result.canceled ? null : result.assets.map((asset) => asset.uri);
};

export const pickPictures = async (multiple: boolean): Promise<ImportedPicture[]> =>
	withOtaDeferred(async () => {
		notOnIpadYet("Adding pictures");
		const result = await launchImageLibraryAsync({
			mediaTypes: ["images"],
			allowsMultipleSelection: multiple,
			orderedSelection: multiple,
			quality: 1,
		});
		if (result.canceled) return [];
		return Promise.all(result.assets.map((asset) => RihaInk.importPicture(asset.uri)));
	});

export const takePhoto = async (): Promise<ImportedPicture | null> =>
	withOtaDeferred(async () => {
		notOnIpadYet("Taking photos");
		const { granted } = await requestCameraPermissionsAsync();
		if (!granted)
			throw new Error("Allow camera access in Android settings to take photos");
		const result = await launchCameraAsync({ mediaTypes: ["images"], quality: 1 });
		const asset = result.assets?.[0];
		return asset ? RihaInk.importPicture(asset.uri) : null;
	});

export const sharePdf = async (document: NoteDocument, pages: Page[] = document.pages) =>
	withOtaDeferred(async () => {
		notOnIpadYet("PDF export");
		const uri = await RihaInk.exportPdf(pages.map(pageSpec), document.title);
		await shareAsync(uri, { mimeType: "application/pdf" });
	});

/** For share sheets that offer no way to keep a file on the device. */
export const savePdf = async (document: NoteDocument) =>
	withOtaDeferred(async () => {
		notOnIpadYet("PDF export");
		const uri = await RihaInk.exportPdf(document.pages.map(pageSpec), document.title);
		await RihaInk.saveToDownloads(uri, "application/pdf");
	});

export const sharePicture = async (page: Page, title: string) =>
	withOtaDeferred(async () => {
		notOnIpadYet("Picture export");
		const uri = await RihaInk.exportPicture(pageSpec(page), title);
		await shareAsync(uri, { mimeType: "image/png" });
	});

export const libraryJson = () =>
	JSON.stringify({ items: Object.values(useLibraryStore.getState().items) });

/** Adds a backup's library. Its files are already unpacked by then. */
export const applyBackup = (library: string) => {
	mergeBackup(library);
	indexNewPages();
};

/** Keeps a copy in Downloads, then offers to send one elsewhere. */
export const shareBackup = async () =>
	withOtaDeferred(async () => {
		notOnIpadYet("Backup");
		const now = new Date();
		const date = [now.getFullYear(), now.getMonth() + 1, now.getDate()]
			.map((part) => String(part).padStart(2, "0"))
			.join("-");
		const uri = await RihaInk.createBackup(libraryJson(), `Riha Notes ${date}`);
		await RihaInk.saveToDownloads(uri, "application/octet-stream");
		await shareAsync(uri, { mimeType: "application/zip" });
	});

/** False when the picker was cancelled. */
export const pickBackup = async () =>
	withOtaDeferred(async () => {
		notOnIpadYet("Restoring a backup");
		const result = await getDocumentAsync({ type: "*/*", copyToCacheDirectory: false });
		const asset = result.assets?.[0];
		if (!asset) return false;
		applyBackup(await RihaInk.restoreBackup(asset.uri));
		return true;
	});
