# PERFORMANCE.md

How to keep ytms fast, and how to find out why it isn't, for people and coding agents. Read it before changing a list, a
row, a card or anything that runs at launch, and when someone says it feels slow. No page opens or scrolls slower than
on main.

## What to catch by reading

Each of these has slowed or frozen ytms, or nearly shipped. Look for them in your own diff and in every PR you review.

| In the code | What it does | Instead |
|---|---|---|
| A control in every row at `opacity(0)`, a `Menu` above all | It's built all the same. The rows' hidden "…" menus were a quarter of the time Liked Songs blocked | Make it once the pointer has been over the row, or VoiceOver is on (`SongTableRow`) |
| Links in every row, or `onHover` in what scrolls | Two names as buttons with menus were a fifth of a song row; rows passing under the pointer were drawn again, "…" menu and all | Plain text until the pointer has rested on the row; `onRestingHover` |
| Rows of different heights in one `LazyVStack` | SwiftUI guesses the height again and again: the end of the list creeps, at 50% CPU, on some launches only | Rows of one height; headings as tall as a row, or in a `VStack` of their own |
| A grid of covers in a `ScrollView` | With scroll bars always shown, a page that only just fits freezes the app | `SteadyScrollView` (`AGENTS.md`, Pages of covers) |
| `.viewAligned` on a vertical list | Slow notches of a mouse wheel move nothing | No snapping |
| A picture decoded as it's drawn (`AsyncImage`, `Image(nsImage:)` of a JPEG) | It's decoded on the main thread at each new size: 0.3 s stalls while the window resizes | `ArtworkView`, which goes through `Covers` |
| Blurs and materials on cards that scroll | Drawn again every frame | One flattened layer: `.drawingGroup()` on the blur |
| Sorting, grouping or making sets of the whole library in a `body`, or on each key typed | Thousands of items, at every update | Do it when the library changes and keep it (`LibraryIndex.searchable`) |
| A file read, a request or a sort at launch or as a page opens, for a view nobody has picked | Everyone pays for it | Start it when it's picked |
| Loading a whole list again after one change | Many pages of requests, and every row made anew | Change the one item in memory (`LibraryIndex.set`) |
| A request for each row | Hundreds at once | Started by the person, a few at a time, cached, stopped when they leave |
| Asking for something on every tick of the player | It runs all day | Ask only once the answer could matter (the crossfade's AirPlay check) |
| Disk, JSON or image work on the main thread | A stall each time | Off it: a queue (`LibraryIndex`) or a `@concurrent` function (`DesktopWidgets`) |
| An animation that goes on in a covered or hidden window | CPU and battery for nothing | Follow the window's occlusion, as `LivingArtwork` does |

Tests catch some of these: hidden menus in rows, a list that creeps, a grid that freezes, a page that slows down with the
library (`CostTests`, `PageFuzzTests`), hidden glass and an app that never rests (`scripts/e2e.sh`). The others are only
caught by reading.

## When it feels slow

1. **Ask what, where and compared with what**: which click, which page, how many songs, and which app is the fast one.
   The installed ytms is a release build; ytms-dev is a debug build.
2. **Compare with main before changing anything.** Build both with `./scripts/package.sh --debug`, each in its own
   worktree. Run one, time it, quit it, run the other, and go round at least twice:

   ```bash
   open -g dist/ytms-dev.app              # -g: behind what's in front; then give it 20 seconds
   ./scripts/measure-pages.py liked allSongs
   ```

   Go by `blocked` and `longest`: `settled` also counts a list that has loaded again by then. If main is as slow, the
   change didn't cause it: say so, and give the fix a PR of its own.
3. **See what it was doing.** `app_state`'s `hangs` (the dev harness) has every stall over 0.1 s, with the click before
   it and the busiest functions. For more, `sample <pid> 5 1 -file out.txt` while the pages switch.
4. **Take the suspect out and time it again**, one at a time. A function high in a sample is a hint, not a cause: the
   rows' column layout was 15% of the samples of a page opening, and leaving its work out saved nothing.
5. **Keep only what helped**, and put before and after in the PR (`AGENTS.md`, Pull requests): both builds, how many
   songs, how many rounds, the range.

| In a stack | It usually means |
|---|---|
| `AccessibilityNode`, `updateFocus` | Something drives or reads the app through Accessibility: relaunch it and measure again |
| `ScrollViewCommitMutation` and `LazySubviewPlacements`, without end | A page that just fits gains and loses its scroll bar: `SteadyScrollView` |
| `LazySubviewPlacements` alone, for a moment | The rows that show are being built: make the row cheaper |
| `_findAnySubviewNeedingAutoLayoutEngine`, `updateNSView` | AppKit views in the page, such as menus and text fields: have fewer |
| `CGImageSource`, `ImageIO` on the main thread | A picture decoded as it's drawn |

## What makes the numbers wrong

- **Signed out.** Pages are empty and open at once. A launch waiting for the Keychain password counts as signed out;
  `measure-pages.py` stops when it sees it.
- **Driven through Accessibility** (computer use, UI scripting). SwiftUI then keeps an accessibility tree until the app
  quits, and pages open about three times slower. Use the harness's `ui`, and relaunch before handing the app to anyone.
- **Different kinds of build**, window sizes or libraries.
- **Something else running**: a build, tests, the first 20 seconds after launch.
- **One launch.** Some faults show on 7 launches of 10, so one clean run proves nothing.
- **A covered window**, for GPU use: it isn't drawn. CPU and stalls can be measured behind other windows.
- **A test off screen**, for animations: a page with one word took as long as a full one. It's fine for what a view
  costs to build.

Only launch builds that `package.sh` signed. A copy signed again by hand (`codesign --sign -`) is another app to macOS,
which then asks for the Keychain password at every launch, and may make the real ytms-dev ask too.

## Known, not fixed

- A page's way in takes about half a second, however fast the page is.
- Hiding and showing the sidebar stalls for 0.2–0.5 s.
- Home, History and the song pages have a tall header in the same `LazyVStack` as their rows; whether their height
  creeps hasn't been checked.
