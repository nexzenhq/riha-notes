import type { TSiteData, TtwitterMetaData, TMetadataIcons, TLink } from "~/types";

// Edit public/site.webmanifest to change the install name, icons and colours.
export const siteData: TSiteData = {
	name: "Riha Notes - Free, open source handwritten notes for Android tablets",
	shortName: "Riha Notes",
	publisher: "rihanotes.nexzen.sh",
	baseUrl: import.meta.env.SITE, // set in astro.config.mjs
	repo: "https://github.com/nexzenhq/riha-notes",
	description:
		"Riha Notes is a handwriting app for Android tablets. Write by hand, draw clean shapes, mark up PDFs and search your handwriting. Completely free, open source and coming soon.",
	ogImage: {
		src: "/ogImage.webp",
		alt: "A page in Riha Notes with hearts, stars and arrows drawn by hand.",
		width: 1200,
		height: 630,
	},
	metadata_color: { light: "#141216", dark: "#141216" },
	author: { name: "Ardzero", url: "https://ardzero.com" },
	keywords: [
		"Riha Notes",
		"handwriting app",
		"Android tablet notes",
		"stylus",
		"PDF annotation",
		"handwriting search",
		"open source",
	],
	robotsDefault: { index: true, follow: true },
};

// regenerate with `bun run generate:icons` from public/favicon.svg
export const icons: TMetadataIcons = {
	icon: [
		{ url: "/favicon.svg", type: "image/svg+xml" },
		{ url: "/favicons/favicon.ico", sizes: "any" },
		{ url: "/favicons/favicon-32x32.png", sizes: "32x32", type: "image/png" },
		{ url: "/favicons/favicon-48x48.png", sizes: "48x48", type: "image/png" },
	],
	shortcut: "/favicons/favicon.ico",
	apple: [{ url: "/favicons/apple-touch-icon.png", sizes: "180x180", type: "image/png" }],
};

// Defaults; a route can override them.
export const twitterMetaData: TtwitterMetaData = {
	card: "summary_large_image",
	title: siteData.name,
	description: siteData.description,
	image: siteData.ogImage.src,
	creator: "@ardzero_",
};

export const navLinks: TLink[] = [
	{ label: "Free", href: "/#free" },
	{ label: "Open source", href: "/#open-source" },
	{ label: "Features", href: "/#features" },
	{ label: "Google Drive", href: "/#drive" },
	{ label: "Privacy", href: "/privacy" },
];

/** The Google Form that collects early testing emails. `field` is its email question. */
export const inviteForm = {
	url: "https://docs.google.com/forms/d/e/1FAIpQLSdCkkQeOPZedGgm7HM7zDNnDeSAzHtva5pEfdCOEJILOF7OZw",
	field: "entry.376886026",
};
