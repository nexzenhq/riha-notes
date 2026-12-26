import { useLocalSearchParams, useRouter } from "expo-router";
import { useEffect } from "react";
import { ActivityIndicator, View } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { importPdfDocument } from "@/services/files";
import { attempt } from "@/stores/notice-store";

/** Imports a PDF opened from another app, then shows it. */
const ImportScreen = () => {
	const { uri } = useLocalSearchParams<{ uri: string }>();
	const router = useRouter();
	// oxlint-disable-next-line rune/no-unreasoned-state-sync -- runs the import handed over by Android once per file
	useEffect(() => {
		if (!uri) return router.replace("/");
		void attempt(() => importPdfDocument(uri, null)).then((document) => {
			router.replace("/");
			if (document) router.push({ pathname: "/note/[id]", params: { id: document.id } });
		});
	}, [uri, router]);
	return (
		<View className="flex-1 items-center justify-center gap-4 bg-screen">
			<ActivityIndicator size="large" colorClassName="accent-accent" />
			<AppText tone="muted">Importing</AppText>
		</View>
	);
};

export default ImportScreen;
