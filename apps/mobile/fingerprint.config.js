/**
 * Native fingerprint config for OTA compatibility.
 *
 * Hashing local native modules by file ensures Kotlin edits in modules/riha-ink
 * always require a new APK. Including persisted storage/backup schemas forces
 * data-format changes through the APK + Google Drive backup path as well.
 */
module.exports = {
	nativeModuleSourceType: "files",
	extraSources: [
		{ type: "file", filePath: "certs/certificate.pem", reasons: ["otaCodeSigning"] },
		{ type: "file", filePath: "src/services/db.ts", reasons: ["savedDataFormat"] },
		{ type: "file", filePath: "src/services/files.ts", reasons: ["savedDataFormat"] },
		{ type: "file", filePath: "src/types/library.ts", reasons: ["savedDataFormat"] },
		{
			type: "file",
			filePath: "src/stores/settings-store.ts",
			reasons: ["savedDataFormat"],
		},
		{ type: "file", filePath: "src/stores/tool-store.ts", reasons: ["savedDataFormat"] },
	],
};
