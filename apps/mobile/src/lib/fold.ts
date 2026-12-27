/** Lower case without Latin accents, so "acao" and "AÇÃO" both find "ação". Other scripts keep their marks. */
export const fold = (text: string) =>
	text
		.normalize("NFD")
		.replaceAll(/[\u0300-\u036F]/gu, "")
		.toLowerCase();
