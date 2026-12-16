# ytms.kasvith.me

Landing page for [ytms](https://github.com/kasvith/ytms). Astro 7 + Tailwind 4, static output, served by
Cloudflare Workers (static assets). Everything web-related lives in this directory.

```sh
pnpm install
pnpm dev          # http://localhost:4321
pnpm build        # → dist/
pnpm cf-preview   # build + run locally on the Workers runtime
pnpm deploy       # build + wrangler deploy (needs `pnpm exec wrangler login` once)
```

- Releases come from `CHANGELOG.md` at build time, the checkout's or GitHub's, whichever is newer
  (`parseChangelog` in `src/data/site.ts`): the `/changelog/` page, the landing page's release card (`ReleaseNotes.astro`), the version on the install
  card and the llms files. Redeploy after a release; `release.yml` does it through `CF_DEPLOY_HOOK`. A failed
  fetch hides them rather than breaking the build.
- A feature row or highlight card for an unreleased version gets `since: 'x.y.z'` in `src/data/site.ts`
  (`shipped`): it stays off the site and llms.txt until the changelog's latest release is that version, so
  the release's rebuild puts it live, and it says "New in x.y.z" while that release is the latest.
- The copy lives in `src/data/site.ts`. It claims only what the latest release does (check `../Sources/` and
  `CHANGELOG.md`), and says nothing about milestones or plans.
- The window, Up Next, Now Playing and menu bar mockups are HTML replicas of the design prototype
  (`Main.dc.html` and `glass.css` in the design canvas linked from `PLAN.md`), with its accent red and
  real album covers (`src/assets/art/`, for illustration). 1em is 10 design px at each replica's root, so each scales as one picture.
- Pictures go in `src/assets/` and show through `<Image>` from `astro:assets` (`pic('name')` in `site.ts` finds one in
  `src/assets/art/`), or `getImage()` for a CSS background (`albums.*.art`), so the build serves them as WebP. Only
  files that need a fixed URL stay in `public/` (favicons, `og.png`, `icon.png`).
- Under 640 px the home page's window is `PhoneStage.astro`: a close-up you swipe from player to player, made of pictures
  of `AppWindow.astro` (`src/assets/phone/`, one for each appearance with Liquid Glass on and off), since the live window
  is too heavy to move on a phone. **Retake them whenever `AppWindow.astro` or what it shows changes:** on a Mac with
  Chrome, run `pnpm build && pnpm preview`, then in another shell `node scripts/phone-pictures.mjs` (give it the address
  if it isn't `http://localhost:4321/`), and build again. It writes the pictures and `layout.json`, where the players sit
  in them. Where each view looks is in `src/data/phone.ts`; a change there needs new pictures too, as they leave out what
  no view shows. Use `pnpm preview`, not `python3 -m http.server`, which drops some of the covers.
- Light and dark follow the system through `light-dark()`, so a subtree can be pinned with `color-scheme`
  (Now Playing and the social card are always dark). Don't use Tailwind's `dark:` variant.
- SEO: canonical/OG/Twitter tags and JSON-LD (`SoftwareApplication`, `FAQPage`) are in
  `src/layouts/Base.astro` and `src/pages/index.astro`; a single `/sitemap.xml` via `@astrojs/sitemap` (a
  build hook in `astro.config.mjs` folds its index + chunk into one file; the old `/sitemap-index.xml`
  redirects to it via `public/_redirects`). `/llms.txt` (a curated fact sheet) and `/llms-full.txt` (every
  page as text) are generated from the same data as the pages; their shared opening is `src/data/llms.ts`.
- Content pages are data-driven: how-to guides (`/guides/<slug>/`) from `src/data/guides.ts`, and "ytms vs X"
  pages (`/<slug>-alternative/`) from `src/data/compare.ts`. Check every claim about Google's or anyone
  else's app against their own docs, link the source, and say plainly where the other app does more.
- Legal: no YouTube or YouTube Music logos, wordmarks or brand colours; the footer carries
  "Not affiliated with Google or YouTube…" (`site.legal`).
- `public/install.sh` is the `curl | sh` installer and updater. Check it with `sh -n public/install.sh`
  (and `shellcheck` if you have it); `YTMS_DEST=$(mktemp -d) sh public/install.sh` tries a real install.
- Social card: `public/og.png` is a screenshot of `/og/`. After changing it, run `pnpm build`, serve
  `dist/` (`python3 -m http.server 4322 --directory dist`), then:
  `"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --hide-scrollbars --window-size=1200,630 --screenshot=public/og.png http://localhost:4322/og/`
- Reddit post image: `promo/ytms-reddit.png` (not served) is a screenshot of `/reddit/`, made the same way with
  `--force-device-scale-factor=2 --window-size=1920,1080 --virtual-time-budget=4000 --screenshot=promo/ytms-reddit.png http://localhost:4322/reddit/`.
- Icon: `public/favicon.svg` is the app icon ("Two into one", Ember; the app's masters are in `../Assets/AppIcon/`)
  cropped to its rounded square. `public/icon.png` is the same at
  512 px, made the same way with `--default-background-color=00000000 --window-size=512,512` and
  `http://localhost:4322/favicon.svg`. `public/favicon.ico` is the same at 32 px (a PNG inside an ICO), and
  `public/apple-touch-icon.png` is 180 px and full-bleed (the SVG's viewBox cropped to `160 160 704 704`,
  since iOS rounds the corners itself).
- pnpm 12 runs dependency build scripts only when they're allowed: `allowBuilds` in `pnpm-workspace.yaml`.

## Cloudflare

`wrangler.jsonc` binds the Worker to the custom domain `ytms.kasvith.me` (the `kasvith.me` zone must be
on the same Cloudflare account), and `workers_dev: false` keeps a second copy off `*.workers.dev`. For Git-based deploys, create a Worker from this repo with root
directory `site`, build command `pnpm build`, deploy command `pnpm exec wrangler deploy`. Then add a deploy
hook and store its URL as the repo's `CF_DEPLOY_HOOK` secret, so `release.yml` rebuilds the site (and its
"What's new") after each release.
