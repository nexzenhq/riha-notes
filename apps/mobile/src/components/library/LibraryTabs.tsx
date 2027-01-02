import { DocumentsIcon, MagnifierIcon, StarIcon } from "@/components/ui/icons";
import { usePathname, useRouter } from "expo-router";
import { Pressable, View } from "react-native";

import { AppText } from "@/components/ui/AppText";
import { Icon, type SolarIcon } from "@/components/ui/styled";

const TABS: { href: "/" | "/search" | "/favorites"; label: string; icon: SolarIcon }[] = [
	{ href: "/", label: "Documents", icon: DocumentsIcon },
	{ href: "/search", label: "Search", icon: MagnifierIcon },
	{ href: "/favorites", label: "Favourites", icon: StarIcon },
];

export const LibraryTabs = () => {
	const pathname = usePathname();
	const router = useRouter();
	return (
		<View accessibilityRole="tablist" className="flex-row justify-center">
			{TABS.map(({ href, label, icon }) => {
				const selected =
					href === "/"
						? pathname === "/" || pathname.startsWith("/folder")
						: pathname === href;
				return (
					<Pressable
						key={href}
						accessibilityRole="tab"
						accessibilityLabel={label}
						accessibilityState={{ selected }}
						onPress={() => router.navigate(href)}
						className="h-14 max-w-40 flex-1 items-center justify-center gap-0.5"
					>
						<Icon
							icon={icon}
							colorClassName={selected ? "accent-accent" : "accent-muted"}
						/>
						<AppText variant="label" tone={selected ? "accent" : "muted"}>
							{label}
						</AppText>
					</Pressable>
				);
			})}
		</View>
	);
};
