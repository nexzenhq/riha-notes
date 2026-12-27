// @ts-check
import { defineConfig, fontProviders } from "astro/config";
import sitemap from "@astrojs/sitemap";
import tailwindcss from "@tailwindcss/vite";

export default defineConfig({
	site: "https://rihanotes.nexzen.sh",
	integrations: [sitemap()],
	// Every page keeps one URL with no trailing slash.
	trailingSlash: "never",
	// Pages build to privacy.html, which vercel.json serves at /privacy (cleanUrls).
	build: { format: "file" },
	vite: { plugins: [tailwindcss()] },
	// Managed via Astro's Fonts API (https://docs.astro.build/en/guides/fonts/)
	fonts: [
		{
			provider: fontProviders.fontsource(),
			name: "Sora",
			cssVariable: "--font-sora",
			weights: ["300 800"],
			fallbacks: ["sans-serif"],
		},
		{
			provider: fontProviders.fontsource(),
			name: "Bricolage Grotesque",
			cssVariable: "--font-bricolage",
			weights: ["200 800"],
			fallbacks: ["sans-serif"],
		},
	],
});
