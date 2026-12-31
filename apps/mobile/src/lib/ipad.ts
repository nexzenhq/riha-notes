import { Platform } from "react-native";

/** The iPad app shares this UI, but cannot read handwriting, search inside notes or back up to Google Drive yet. */
export const isIpad = Platform.OS === "ios";
