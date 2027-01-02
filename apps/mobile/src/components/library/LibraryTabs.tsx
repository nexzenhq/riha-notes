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

/** Floating pill, see-through like the menus. It has no blur of its own: `HeaderScreen` already blurs what is behind it. */
export const LibraryTabs = () => {
	const pathname = usePathname();
	const router = useRouter();
	return (
		<View
			accessibilityRole="tablist"
			className="mx-3 flex-row self-center rounded-full border border-border bg-menu p-1"
		>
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
						className="h-15 w-27 shrink items-center justify-center gap-0.5 active:opacity-60"
					>
						{/* A view of its own: on Android a background that appears later loses its round corners. */}
						{selected && (
							<View className="absolute inset-0 rounded-full bg-accent-soft" />
						)}
						<Icon
							icon={icon}
							size={25}
							colorClassName={selected ? "accent-accent" : "accent-foreground"}
						/>
						<AppText variant="label" tone={selected ? "accent" : "default"}>
							{label}
						</AppText>
					</Pressable>
				);
			})}
		</View>
	);
};
