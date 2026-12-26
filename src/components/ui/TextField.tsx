import { TextInput, type TextInputProps } from "react-native";

import { cn } from "@/lib/cn";

type TextFieldProps = TextInputProps & { className?: string };

export const TextField = ({ className, ...props }: TextFieldProps) => (
	<TextInput
		placeholderTextColorClassName="accent-muted"
		selectionColorClassName="accent-accent"
		cursorColorClassName="accent-accent"
		className={cn(
			"min-h-11 rounded-xl bg-raised px-4 py-2.5 font-sans text-[15px] text-foreground",
			className,
		)}
		{...props}
	/>
);
