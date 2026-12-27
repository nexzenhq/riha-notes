# Riha Notes web

The static Astro site at rihanotes.nexzen.sh: a home page and the app's privacy policy. It started as a copy of the Wappy site. Google requires both pages for the Drive login, so keep them online.

- Keep `src/pages/privacy.astro` true to the app. Update it and its date when the app's permissions, network use, Google scopes or backup rules change.
- The home page must keep saying what Riha Notes does with Google Drive and link to the privacy policy.
- `InviteForm.astro` posts early testing emails to a Google Form (`inviteForm` in `siteData.ts`). The page cannot read Google's answer, so if the form or its question changes, send a test signup and check the form's Responses tab.
- Riha Notes is completely free, with no subscription or paywall. Say so prominently.
- Names, links and metadata live in `src/lib/data/siteData.ts`. App pictures live in `src/assets/app/`, without the status bar.
- Use `data-reveal` for entrance motion and `data-reveal-group` to stagger children.
- After changing `public/favicon.svg`, run `bun run generate:icons`.

## Verify

`bun run verify` and `bun run build`, then look at `/` and `/privacy` on a phone and a desktop width.

## Deploy

Vercel is connected to the GitHub repo (project `riha-notes`, root directory `apps/web`). A push to `main` publishes the site and other branches get a preview, but only when something in `apps/web` changed (`ignoreCommand` in `vercel.json`). The repo has to stay public: Vercel's free plan does not connect private organization repos.
