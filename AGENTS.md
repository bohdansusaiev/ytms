# AGENTS.md

Guidance for coding agents in this repository. This file is the source of truth; `CLAUDE.md` only
points here.

## What this is

**ytms** is a native macOS client for YouTube Music, in pure Swift: SwiftPM, SwiftUI (AppKit only
where SwiftUI can't), **no third-party dependencies**. Deployment target is **macOS 15**; releases ship
an app for Apple silicon and one for Intel (`package.sh --intel`); it's designed for macOS 26. A macOS 26 API
goes behind `if #available(macOS 26, *)` with a macOS 15 fallback (Style.swift's `glassCircle()`), or gets one
path for both (`observeChanges` for `Observations`, `SignInWebView` for `WebView`). `PLAN.md` is the plan
and roadmap, `DESIGN.md` how the app looks and behaves, `PERFORMANCE.md` how it stays fast; the clickable design is the
canvas linked in the first two.

`../ytm-rs` (GPL-3.0) is a **protocol reference only**: reuse facts (endpoints, headers, client
ids, itags), never translate its code.

## Commands

```bash
swift build                 # compile; the source of truth
swift test                  # Swift Testing; YTMKit tests run offline against recorded fixtures
./scripts/test.sh           # the same tests, in processes side by side: under a minute (--fuzz 200: more rounds)
./scripts/e2e.sh            # end-to-end tests: launches ytms-e2e.app, an app of its own, on a pretend YouTube Music
swift run ytms              # launch the app unbundled (no Dock identity; its title bar is an old app's: see package.sh)
./scripts/package.sh        # build release + assemble and ad-hoc sign dist/ytms.app (--open to launch)
./scripts/package.sh --debug --open   # debug app dist/ytms-dev.app (com.kasvith.ytms.dev), dev harness
./scripts/lint.sh          # CI's lint: the SwiftLint .swiftlint.yml pins, strict (a warning fails)
```

- **Layout:** `Sources/YTMKit` (protocol, no UI), `Sources/ytms` (the app), `Tests/` (what each target is for: Tests);
  `Sources/ytmsWidgets` (desktop widgets) and `Sources/WidgetShared` (shared with the app), below.
- **Site** (ytms.kasvith.me) is a self-contained Astro + pnpm project in `site/` (see
  `site/README.md`); never add JS tooling to the repo root. `site/public/install.sh` is the
  `curl | sh` installer/updater; it verifies `ytms.zip.sha256`.
- **CI/Release:** `ci.yml` (build + test + lint) runs only when the app's files change (its `paths`; add any new
  folder the app is built from), so a docs or site commit has no CI run of its own. `release.yml` on a `v*` tag
  builds `ytms.app` for Apple silicon and for Intel (one `swift build` makes both, in parallel), git-cliff notes, a
  GitHub Release (a DMG for each, plus the stable `ytms.zip` and `ytms-intel.zip` with their `.sha256`), commits
  `CHANGELOG.md` (`[skip ci]`) and POSTs the `CF_DEPLOY_HOOK` secret so the site rebuilds.
  `site.yml` builds the site when `site/**` changes; on main it then POSTs the same hook.
- **Discord:** after a release, release.yml calls `discord.yml`, which posts the notes and downloads to the server's
  webhook (the `RELEASE_DISCORD_WEBHOOK` secret). `.github/scripts/discord-release.sh v0.0.24 --dry-run` prints the
  message.
- **Dev harness:** debug builds serve an MCP server on 127.0.0.1:47811 (`Sources/ytms/Dev/`), registered
  as `ytms-dev` in `.mcp.json`: `app_state` (player, decks, account, the `devLog` timeline), `search`, `play`,
  `control`. Use it to see what the running app is doing. It never returns credentials or the account's name.
- **Diagnostic log** (`Sources/ytms/Diagnostics/`): `devLog` runs in release builds too. It only hands the line to
  `DiagnosticLog`'s utility queue, which redacts it (URL queries, the home folder, emails, `PL…` playlists, the saved
  accounts' names, handles and IDs) and appends it to `Application Support/ytms/Logs/<bundle id>.log` (3 days, 5 MB).
  Mark a song with `loggedSong` or `QueueItem.logged`; never log searches, names or playlist titles. Settings ›
  Advanced copies it as a JSON report (`DiagnosticReport`).
- **Updates** (`Sources/ytms/Updates/`): off in this fork (`currentVersion` is nil), so a release
  of the original can't replace it. Upstream, `UpdateChecker` GETs the `kasvith/ytms` releases list at launch, then
  every 5 minutes (default), hourly, daily or weekly (Settings › General), against `CFBundleShortVersionString`
  (nil under `swift run` → off). A newer tag shows in the menu bar panel, dots its icon until seen and posts one
  notification; each opens the update window (git-cliff notes since this version). `UpdateInstaller` fetches
  that version's `ytms.zip`, checks `.sha256`, bundle id, version and `codesign --verify --strict`, swaps it in,
  relaunches. To see it, run `VERSION=0.0.0 ./scripts/package.sh --open` (an ad-hoc build may get notifications
  only from `/Applications`).
- **App icon** (`Assets/AppIcon`): `ytms-icon` is the icon; `movingBars`, `stillBars` and `playBadge` are what the Dock
  can show while a song plays (`PlayingIcon`, Settings › Appearance), and `ground` is the icon without its mark, which
  `DockIcon` moves the bars on. Those four are the icon's colours a step brighter. Each PNG is its SVG in headless
  Chrome at 1024 px on a transparent page. A colour change goes to all of them and to the site's copies
  (`site/README.md`).
- **Widgets** (`Sources/ytmsWidgets`): a SwiftPM executable linked with `-e _NSExtensionMain` that package.sh
  wraps as `Contents/PlugIns/ytmsWidgets.appex` (sandboxed, signed before the app). The app's `DesktopWidgets`
  writes a `WidgetSnapshot` plus small covers to `~/Library/Application Support/ytms/Widgets`, which the extension
  may read through a sandbox exception (not an app group, so ad-hoc builds work too), and reloads the timelines.
  The buttons are `AudioPlaybackIntent`s in `Sources/WidgetShared`, so they run in the app's process;
  package.sh makes their `Metadata.appintents` with Xcode's `appintentsmetadataprocessor`.
- **The Google session** goes to YouTube alone and is kept in the Keychain alone. A signed request uses
  `YouTubeConnection.session` (no disk cache, no cookie store, nothing personal sent on to another host), never
  `URLSession.shared`: its cache writes the headers to disk. Only pictures use that one. Keychain writes go through
  `SavedSessions`, which keeps a late answer from putting back a session signed out of.
- **Hardened runtime:** package.sh signs with it, so no other program can read ytms's memory. `Packaging/App.entitlements`
  lets JavaScriptCore compile, without which the challenge solver runs several times slower.
- **No warnings.** Every target treats compiler warnings as errors (Package.swift's `strict`), and lint.sh runs
  SwiftLint `--strict`, so a warning fails `swift build` here and CI's build, test and lint jobs. Fix it where it
  shows up, before committing. Silence one only where the fix is worse, with a comment saying why (Player.swift's
  `file_length`: splitting it would undo the queue's `private(set)`).
- **Tests never hit the network.** Parsers run against real responses saved under
  `Tests/YTMKitTests/Fixtures/`; live checks are opt-in (`YTMS_LIVE=1 swift test`).

## Tests

`swift test` runs all but the last of these, here and on CI:

| | What it does | When it fails |
|---|---|---|
| `YTMKitTests`, `ytmsTests` | Parsers, player and saved data, piece by piece | |
| `ytmsUITests` | The real main window, off screen, on a pretend YouTube Music (`FakeYouTube`): what every page says (`OutlineTests`), what its controls do (`JourneyTests`), what it costs to open (`CostTests`) | An outline that was meant to change: `YTMS_RECORD=1 swift test --filter outline`, and commit the changed `Outlines/` |
| `…FuzzTests` in all three | Made-up libraries, window sizes, moves, queues and responses, against rules that hold for all of them | `YTMS_FUZZ_SEED=<the seed it names> swift test --filter <the test>` runs that case again |
| `ytmsE2ETests` | The packaged app, launched by `scripts/e2e.sh` as `ytms-e2e` (its side: `Sources/ytms/Dev/E2E.swift`): opens, plays, quits and comes back, copes with YouTube Music failing, rests when nothing happens | Its logs, crash reports and what each thread was doing are in `dist/e2e-logs` |

- `scripts/e2e.sh` isn't on CI for now: on its runners a song never starts playing in one or two of its tests each
  run (December 2026), and why isn't known yet. So run it here, for every PR that changes the app (Pull requests).
- CI runs the same few seeds every time. After changing a page, a list or the player, try new ones:
  `YTMS_FUZZ_ROUNDS=200 swift test --filter '[Ff]uzz'`.
- A bug fixed gets a test that fails without the fix: take the fix out, see it fail, put it back. A test that was never
  seen failing may not be able to: the first page fuzz test passed with the old freeze put back.
- `TestWindow.settle()` is the wait in a window test: until the app has nothing left to do. Never sleep for a guess.
- **No test takes the focus** of whoever is at this Mac. `ytms-e2e` is a background app behind every window, and a run
  fails if it comes to the front. Keep it so: anything that needs an app in front runs on CI alone.
- The in-process outline can't tell a SwiftUI `Menu`'s name, nor what's in the menu bar, the Dock or a menu that's open.

## Issues

The forms in `.github/ISSUE_TEMPLATE` say what a bug report and a feature request need. `gh issue create` skips them:
use the same headings, and the label (`bug`, `enhancement`).

- One bug or idea each. Parts that can ship apart are issues of their own, linked to each other.
- A feature that's ready to build also says where it goes in the code, what to keep in mind (design, saved data,
  privacy), **Done when** as a checklist that can be tested, and what isn't part of it. #35 is an example.

## Pull requests

Every change goes through a PR to main, docs too: one for each issue, on a branch named for it (`fix/player-edges`).
Only `release.yml` pushes to main. A PR is merged once CI is green and the maintainer has said so.

**Before you open it**, run what the change calls for. CI does the first row only:

| The PR changes | Run | Put in the PR |
|---|---|---|
| Anything in the app | `swift test`, `./scripts/lint.sh` | That they pass |
| Anything in the app | `./scripts/e2e.sh` (2.5 minutes; silent, behind other windows) | How many of its tests passed |
| A page, list, row or card, or the launch | `./scripts/measure-pages.py` on main and on the branch, in turn, twice or more (`PERFORMANCE.md`); for the launch, `app_state`'s `hangs` | Before and after, in numbers |
| A page, a list or the player | `YTMS_FUZZ_ROUNDS=200 swift test --filter '[Ff]uzz'` | How many rounds passed |
| Anything people see | Both builds side by side, through `DESIGN.md`'s checklist | Before and after, in words or pictures; the canvas board it follows |

If a page got slower, or a test fails, fix it before opening the PR. If a step can't be done (not signed in, say), open
it and say so. Run it all again after a change made in review.

**Title:** a conventional commit, as the line someone reads in the release notes: what they get or what no longer goes
wrong, in plain words, not what the code does. `fix: See all on a channel's Videos shows every one, not just the first
ten`, not `fix: pagination in ChannelView`. Commits are written the same way.

- `feat:`, `fix:` and `perf:` reach the notes; `docs/chore/ci/build/refactor/style/test` don't, and `*(site)` scopes are
  left out of the app's.
- **Docs-only PRs skip CI** (Mac runners are scarce): put `[skip ci]` in the branch's last commit message, which is what
  GitHub reads for a PR, and in the PR's title and squash subject, for main. Not with app code, nor with `site/**` (it
  would skip the site's deploy). Never tag a release on such a commit: `release.yml` would be skipped too.

**Text:** short, for someone who hasn't seen the code. Fill in `.github/PULL_REQUEST_TEMPLATE.md`, its comments taken
out; `gh pr create --body` doesn't add it, so start from the file. Filled in:

```markdown
What changes for the person using ytms, in a sentence or two, and why.

Refs #6

| | Before | After |
|---|---|---|
| Next while paused, the next song still loading | The music started | Stays paused |
| Liked Songs, main thread blocked (1,400 songs, 3 rounds each) | 444–469 ms | 290–402 ms |

**Checked**

- [x] `swift test` and `./scripts/lint.sh` pass
- [x] `./scripts/e2e.sh`: 7 of 7 tests passed
- [x] A page, a list or the player: 200 fuzz rounds passed
- [x] What you tried in the running app

**Not checked:** what you didn't, or couldn't.
```

- **Before and after are both measured or seen**, on main and on the branch: the same Mac, kind of build, window and
  library. Give the range over the rounds and how many songs, not the best one. No change is a result too: post it.
- A change to speed, a bug or a page always has the table. One with nothing to compare (docs, a refactor) says so.
- Where they apply, say which of Apple's guidelines it follows, what it does to saved data, and what it leaves alone.
- "Closes #6" closes the issue on merging, even in "this doesn't close #6". Write "Refs #6" unless it should.
- The repo is public: no account, playlist names or pictures of someone's library.
- No "Generated with" or co-author lines for tools.

**Merging:** squash, its subject the PR's title with `(#N)`, so that fix-ups stay out of the notes; rebase if each
commit deserves a line there. Then check main's own CI run.

## Design

Read `DESIGN.md` before changing anything people see, and go through its checklist in the running app before calling the
change done. Review a PR against it too: build it, and compare each page it changes before and after, at the same window
size. New UI is drawn on the canvas and approved before it's built.

## Saved data

A new version reads everything older ones saved, and **only ever adds** to it. The installed app and the dev app share
`ytms.sqlite` and `downloads.json`, and people go back a version, so an older ytms must also cope with what a newer one
wrote. Check this on every change to a stored type or the schema, and on every PR you review:

- **SQLite** (`AppDatabase.migrations`): append a step; never edit, reorder or drop one that shipped. A step keeps the
  rows that are there and only adds (a table, a nullable column): an older ytms still opens the file after it.
- **A new property on a `Codable` type** is an Optional, or is read with `decodeIfPresent` and a default, as in
  `CrossfadeSettings`. `var isNew = false` isn't enough: Swift's own `init(from:)` ignores the default and throws
  `keyNotFound` on all older data. Saved inside others, so just as strict: `Track`, the cards, `ShelfItem`, `Shelf`.
- **Never** rename or retype a property or an enum case that's saved. A new case in a saved enum is unreadable to older
  versions: write one they know, as `DownloadItem.Kind` does.
- **A lost read is silent.** Most reads are `try?`: a type that no longer decodes shows as missing songs or settings back
  at their defaults, not as an error.
- `SavedDataTests` reads what 0.0.25 saved. A new stored type or format gets a sample there; a sample that stops
  decoding is a bug in the change, never in the sample.

## Pages of covers

A page whose height goes by its width (a grid of covers) scrolls in `SteadyScrollView`, not `ScrollView`. Where macOS
always shows scroll bars (a mouse is plugged in), a page that only just fits otherwise gains and loses its bar without
end: each time its width, and so its height, changes. The app hangs at 100% CPU in SwiftUI's layout, with
`ScrollViewCommitMutation` and `LazySubviewPlacements` in the stack. It isn't laziness: a plain stack did it as often.

## Speed

Read `PERFORMANCE.md` before changing a list, a row, a card or anything that runs at launch, and before saying why
something is slow: what to catch by reading, how to measure against main (`scripts/measure-pages.py`), and what makes
the numbers wrong. Only launch builds that `package.sh` signed: any other makes macOS ask for the Keychain password.

## Swift 6 strict concurrency

Swift 6 language mode. Don't capture a mutable `var` in a `@Sendable`/`Task` closure (snapshot to a
`let`); keep YTMKit types `Sendable`; UI state is `@MainActor @Observable`.

## Title bar (decided on the canvas's Whole app › Title bar board, 2026-12-09)

- **One line.** The bar's centre is the window buttons' (close, minimise, zoom: y 19–33, centre 26), as macOS 26
  draws a toolbar: `WindowChrome.topInset = 26 - toolbarHeight / 2`. Everything in it (sidebar button, Back/Forward,
  the player, Settings, account) sits on that line, sidebar shown or hidden, windowed or full screen. Don't nudge a
  single control to meet the buttons, and don't move the buttons down to the bar: macOS puts them back on every
  resize and full-screen change, and every other window keeps them at 26.
- **macOS 15** has the buttons there too, but only with `.windowToolbarStyle(.unified)` on the window: left to itself,
  a window with no title gets the compact bar, its buttons at 19. Its windows' corners are 10 pt, so the panels' are too
  (`WindowChrome.panelCornerRadius`). To see its layout on a newer Mac, mark a build with the older SDK:
  `vtool -set-build-version macos 15.0 15.5 -replace`, then sign it again.
- **Sidebar.** On macOS 27 it reaches the window's edges, the page going by under its glass, as the system's do (WWDC26,
  session 289); on macOS 15 and 26 it's a panel 8 pt inside them (`WindowChrome.sidebarFloats`). Its rows follow System
  Settings' sidebar icon size (`SidebarRowMetrics`), and it goes grey while another window is in use. Under 980 pt the
  window has no room for it and hides it (`SidebarFitsWindow`).
- **Sidebar button.** Hidden: in the bar after the window buttons (`TopBar.hiddenSidebarLeadingInset`), on glass.
  Shown: the panel's top right, a pill on macOS 26 and round glass on macOS 27. The shortcut is View › Hide Sidebar ⌃⌘S (a focused `showsSidebar` binding),
  not one on the button.
- **No `.toolbarVisibility(.visible, for: .windowToolbar)`.** It held the full-screen toolbar band down, so
  `FullScreenReveal.isShown` was always true and things meant to move with the menu bar never did.
- **Now Playing's Close** is a toolbar item after the window buttons; in full screen it is the header's, shown at rest
  and fading as the menu bar brings the window buttons down.
