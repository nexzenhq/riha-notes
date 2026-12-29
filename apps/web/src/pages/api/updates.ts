import type { APIRoute } from "astro";

import { handleUpdateRequest } from "~/lib/updates";

export const prerender = false;

export const GET: APIRoute = ({ request }) =>
	handleUpdateRequest(request, {
		releasesBaseUrl: import.meta.env.OTA_RELEASES_BASE_URL,
	});
