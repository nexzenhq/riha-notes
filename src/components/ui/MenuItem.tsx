import { Check, type LucideIcon } from "lucide-react-native";
import { Pressable, View } from "react-native";

import { AppText } from "./AppText";
import { Icon } from "./styled";

interface MenuItemProps {
	label: string;
	icon?: LucideIcon;
	detail?: string;
	checked?: boolean;
	danger?: boolean;
	disabled?: boolean;
	onPress: () => void;
}

export const MenuItem = ({
	label,
	icon,
	detail,
	checked,
	danger,
	disabled,
	onPress,
}: MenuItemProps) => (
	<Pressable
		accessibilityRole="menuitem"
		accessibilityLabel={label}
		accessibilityState={{ checked, disabled }}
		disabled={disabled}
		onPress={onPress}
		className={`min-h-12 flex-row items-center gap-3 px-4 py-2 active:bg-raised ${disabled ? "opacity-40" : ""}`}
	>
		{icon && (
			<Icon
				icon={icon}
				size={20}
				colorClassName={danger ? "accent-danger" : "accent-foreground"}
			/>
		)}
		<View className="flex-1">
			<AppText tone={danger ? "danger" : "default"}>{label}</AppText>
			{detail && (
				<AppText variant="caption" tone="muted">
					{detail}
				</AppText>
			)}
		</View>
		{checked && <Icon icon={Check} size={18} colorClassName="accent-accent" />}
	</Pressable>
);

export const MenuDivider = () => <View className="mx-4 h-px bg-border" />;

export const MenuHeading = ({ children }: { children: string }) => (
	<AppText variant="caption" tone="muted" className="px-4 pt-3 pb-1 font-sans-medium">
		{children}
	</AppText>
);
