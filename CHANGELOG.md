# Changelog

All notable changes to ytms are documented here.

## [0.0.26] - 2026-12-17

### Features

- Your library from any menu with Undo, grouped search, playlists by Most liked and All Songs by date (#18)
- A Playlists page with every playlist, under Explore
- Sort by is at the right on Albums and Artists, as on Playlists
- The menu bar icon shows a play triangle while a song plays
- Repeat can repeat one song
- *(playback)* Publish Up Next and artwork through the native Now Playing queue (#31)

### Bug Fixes

- *(downloads)* Songs downloaded before 0.0.12 show who they're by again, not "1 play, 4:13" (#22)
- Liked Songs has no Copy Link or Share, as it's a private list (#25)
- AirPlay no longer takes clicks on the edges of Mini Player and Volume, and VoiceOver says its name
- Albums and Artists stay where you scrolled to while they reload
- VoiceOver reads every page's and shelf's title as a heading
- VoiceOver no longer reads the page behind Now Playing
- Play Next, Add to Queue, Shuffle, a radio or Autoplay off during a crossfade no longer stops or skips a song
- The music no longer stops when Autoplay's songs arrive during a crossfade
- Previous still goes back when the queue changes, or the song ends, while the song before is loading
- Next while a song is still loading no longer brings that song back, or stops the one skipped to
- A seek while the song is still loading is kept, where it used to start from the beginning all the same
- A seek as one song starts to fade into the next stays in the song shown, where it jumped into the next one
- The music no longer stops at a song that's shorter than the crossfade into it
- A song that won't load as it fades in says why, where it stood at 0:00 as if it were playing
- Play works again after the queue has ended or a song wouldn't load, and Next after an error plays the next song
- On the last song with Repeat on, turning Repeat off stops the music at its end, and a song added then comes next
- Next on the last song, then picking another, no longer cuts that one off when Autoplay's songs arrive
- Previous from a song that's still loading, or that won't load, goes straight to the song before
- "Couldn't start … Radio" and other errors go away when the next song plays
- Comments, lengths and lyrics with a time that makes no sense no longer crash ytms
- No blank card, row or comment where YouTube Music lists something twice
- In Britain, Ireland and Portugal, Group by date shows both days when the clocks go forward
- Clicking a song in Downloads that's still waiting no longer crashes ytms
- A song no longer stays silent when Previous is called off just as it starts
- Paused music stays paused on Next and Previous, and a seek back as a song ends stays in that song (#33)

### Performance

- All Songs, Liked Songs and playlists open with about a quarter less work (#23)
- Downloads' Artists and Albums open at once with thousands of songs by one artist or on one album

## [0.0.25] - 2026-12-16

### Bug Fixes

- Search finds the channel it names (a label's, a show's), as Anjunadeep or Boiler Room
- See all on a channel's Videos, Playlists and Latest episodes shows every one, not just the first ten

## [0.0.24] - 2026-12-16

### Features

- A redder app icon: orange into red and crimson, in place of pink and purple
- A larger Settings window, so General and Appearance fit without scrolling
- Quit ytms (⌘Q) in the menu bar panel
- Pick the Dock icon for a playing song: moving bars, the Y with bars or a play badge
- The Dock icon is a step brighter while a song plays

## [0.0.23] - 2026-12-15

### Bug Fixes

- The playhead no longer sticks on an old song's time and length when the song changes while a seek is landing

## [0.0.22] - 2026-12-15

### Features

- Refresh the sidebar's playlists with the arrow on their heading, or View › Refresh Playlists (⌘R)

### Bug Fixes

- After being dragged from one display to another, ytms's window no longer shows up on Desktops it isn't on
- Home opens with the shelves it last showed and refreshes behind them, instead of a spinner
- A playlist you add songs to or remove them from moves to the top of the sidebar at once
- No more blank row in the sidebar when YouTube Music lists a playlist twice
- The sidebar scrolls smoothly with a mouse wheel and stops at the end of the list
- See all on an artist's albums and singles shows every one, not just the first ten

## [0.0.21] - 2026-12-15

### Bug Fixes

- ytms no longer freezes when a page of covers only just fits the window and macOS always shows scroll bars

## [0.0.20] - 2026-12-15

### Features

- Improve mini-player gestures, artwork-tinted progress bar, and accessibility
- *(mini-player)* Refine form transitions, live resize, swipe gestures, and panel polish
- *(ui)* Add Share menu item, sidebar hover-peek, and toolbar/Now Playing polish
- *(library)* Add shared LibraryIndex, library songs/subscriptions endpoints, and MusicQuery
- *(search)* Implement unified contextual search and scoped suggestions
- *(library)* Add All Songs view, artist/album filters, sort rules, and prospective date grouping
- *(downloads)* Redesign full-width Downloads with hierarchy, filters, progress badges, and shared ownership
- *(artist)* Add Artist Top 10 snapshot downloads and hide Dislike on liked songs
- *(layout)* Scale Now Playing proportionally and add edge-drag resizing for left and right sidebars
- *(appearance)* Enforce WCAG AA accent contrast and sync AppKit accent live

### Bug Fixes

- *(comments)* Support multiline comment input, cursor alignment, and mini-player height adjustment
- *(diagnostics)* Read system.accent from global domain instead of app override
- *(diagnostics)* Debounce window resize logging
- *(diagnostics)* Ping HangWatch in common runloop modes to avoid idle modal false positives
- *(widgets)* Coalesce rapid track-transition widget reloads
- *(history)* Expand History view to full window width
- Shuffle no longer takes keyboard focus, ring and all, when the window comes back from the mini player or ⌘H
- *(mini-player)* The mini player no longer opens or comes back with a focus ring on one of its controls
- On macOS 15 the window's close, minimise and zoom buttons line up with the top bar, the panels' corners match the window's, and Now Playing's Close shows in light mode

## [0.0.19] - 2026-12-13

### Bug Fixes

- A song YouTube stops sending partway goes on, from a new visitor ID or YouTube's HLS, and the diagnostic log says why

## [0.0.18] - 2026-12-13

### Features

- ytms runs on Intel Macs too, as an app of its own: each release has a DMG for Apple silicon and one for Intel, and the installer and ytms's own updates fetch the one for your Mac

## [0.0.17] - 2026-12-12

### Features

- Settings › Advanced › Diagnostics: copy a report of what ytms did over the last 3 days, to paste where you ask for help; it never holds your name, email, account IDs, sign-in tokens, searches or playlist names

### Bug Fixes

- The page scrolls on under the top bar's glass, with macOS's soft blur across the whole window; on macOS 26 the bar was a solid band

## [0.0.16] - 2026-12-11

### Features

- Play Opus (itag 251) where the song has it, remuxed to MP4 and served to AVPlayer over loopback HLS
- Comments in Now Playing: read the song's YouTube comments, Top or Newest, like or dislike them, comment and reply
- Drag Now Playing's panel by its edge to make it wider, up to 640 pt; the width is remembered, and a double-click puts it back

## [0.0.15] - 2026-12-09

### Features

- Add collapsible sidebar with stable window chrome and row-edge snapping
- *(YTMKit)* Fetch track credits/description and parse album track play counts
- Add flippable artwork details card, responsive Now Playing layout, and Mini Player info
- Add History/Up Next queue sections, Clear Queue, and consistent SongMenu
- View › Hide Sidebar (⌃⌘S) toggles the sidebar
- ytms runs on macOS 15 too, with Liquid Glass where macOS 26 has it and frosted materials before
- The soft blur under the top bar runs on behind the sidebar to the window's edge
- Switch between YouTube accounts and their brand channels from the account picture's menu; Settings › Accounts lists every sign-in, and today's session becomes the first account

### Bug Fixes

- Adapt toolbar controls to narrow windows and fix artwork hitbox
- Removing a song from Up Next during a crossfade keeps the one fading in
- In full screen, Now Playing's header comes down with the menu bar on frosted glass, above Up Next
- Now Playing's Up Next is the window's list, so it reorders and drags onto playlists the same way
- The Mini Player's Up Next is the same list as the window's and Now Playing's, with History and drag to reorder
- The sidebar's playlists and Liked Songs are asked for again when YouTube Music fails them at sign-in, and an alert says so if it keeps failing
- The page keeps keyboard focus when it's built again at launch, so with keyboard navigation on there's no focus ring on Home

### Performance

- Flatten window and card blurs for smooth 120Hz scrolling
- Covers are decoded once, off the main thread, so resizing the window or going full screen no longer stalls it

## [0.0.14] - 2026-12-08

### Features

- Drag an Up Next row onto a sidebar playlist, or drop a YouTube link on one to save it; Up Next rows reorder by drag again

## [0.0.13] - 2026-12-08

### Features

- A live stream shows LIVE where a song shows its times, and a red dot before the artist where there's little room; its bar sits full, nothing seeks in it, and Control Center shows it live

### Bug Fixes

- The menu bar panel opens under its icon, wherever macOS shows it: in the » overflow or on another screen's menu bar

## [0.0.12] - 2026-12-08

### Features

- Autoplay carries on with the radio it's on, a page at a time, as YouTube Music does, instead of starting a new radio from the last song
- Build your own playlists: drag songs in from anywhere, reorder, sort, add, rename, edit and delete
- An artist's latest video sits big beside Top songs, and a channel's page has its own head with its Latest episodes
- A channel's video, a live performance or an episode plays on its own with Autoplay after it, as YouTube Music plays it
- When YouTube Music has nothing related, Related shows what's similar from the song's radio, as its Autoplay plays

### Bug Fixes

- A long playlist's link plays, shuffles or queues all its songs, not only its first hundred
- Artist, Explore and Related pages can't relay themselves out without end; Related's messages fill the panel again
- A list row's artist comes from its byline when it isn't linked, without its plays or length
- Clicking a seek bar no longer flicks the playhead back to where it was before it lands
- A playlist's description shows: it's read from the header's description shelf, where YouTube Music puts it
- A playlist, album or artist YouTube Music no longer has leaves Recently played and the sidebar, and a banner says so
- A podcast's episodes are credited to its channel, as its page's head names it
- A podcast's page names its channel under its title, and a table drops its Album column when no row has one
- Playback asks for a longer audio cycle, so a busy Mac no longer drops sound when a page opens

### Performance

- The crossfade check asks whether AirPlay is on only once a fade could start, not on every tick
- The desktop widgets' covers are made and written off the main thread

## [0.0.11] - 2026-12-08

### Features

- Save the playing song to a playlist from anywhere
- Select songs and save them to a playlist together
- Play any YouTube or YouTube Music link
- Clear the search field with its ⓧ or Escape

### Bug Fixes

- The window moves by Now Playing's top bar again
- Searching no longer freezes the app
- The app no longer freezes while a song is slow to load
- A page no longer says its load was cancelled
- Clicking away from the search field no longer searches

## [0.0.10] - 2026-12-07

### Features

- Now Playing shows the song's cover, not the app icon (#1)

## [0.0.9] - 2026-12-07

### Features

- A wider Settings window

### Bug Fixes

- The window stays under the pointer when dragged from one display to another

## [0.0.8] - 2026-12-07

### Features

- Double-click the top bar to zoom the window, as with a title bar
- A song played from Home brings its radio, and Recently played keeps an album's song, not the album
- Shelves fill wide windows, their cards growing instead of leaving the row's end empty
- An artist's page shows their audience, subscribers and bio, with Subscribe and a share menu
- An artist's latest videos sit beside their Top songs, and See all opens every one of them
- Song lists link artists and albums to their pages, and the playing song shows its bars

### Bug Fixes

- The playing song shows its bars in an artist's Top songs and latest videos
- An artist's Radio lets the playing song finish, with their mix as Up Next

## [0.0.7] - 2026-12-07

### Features

- Scrub the song from the toolbar, with the times either side

### Bug Fixes

- Dragging the window by the song display no longer opens Now Playing

## [0.0.6] - 2026-12-07

### Features

- Songs stream anonymously, keeping your account out of it

### Bug Fixes

- Songs you play reach your YouTube Music History

## [0.0.5] - 2026-12-07

### Features

- Smart crossfade ends the fade where the music does, so a silent outro never leaves dead air, and Settings › Playback draws the fade
- Desktop widgets show what's playing in three sizes, with play/pause, previous, next, like and Up Next

## [0.0.4] - 2026-12-07

### Features

- ytms checks for updates every 5 minutes, so a fix reaches you soon after it's out

### Bug Fixes

- Leaving full screen with the menu bar down no longer hangs or crashes ytms

## [0.0.3] - 2026-12-07

### Features

- ytms opens on what was playing, paused where you left it
- Home starts with Recently played: the albums, playlists and artists you played from, kept for each account
- Search suggests as you type: your recent searches, then YouTube Music's, then the top artists, albums and songs
- Full screen without the title band: the menu bar brings the window's buttons down on glass, and Now Playing's controls fade while the pointer rests

## [0.0.2] - 2026-12-07

### Features

- A mini player you can keep: the cover, the cover with Up Next & Lyrics, or a strip

### Bug Fixes

- ytms crashed on every Mac but the one that built it, looking for its challenge solver

## [0.0.1] - 2026-12-07

### Features

- *(player)* Two-deck engine with crossfade, gapless albums, media keys and the main window
- *(ytmkit)* Anonymous InnerTube transport, home and search parsing, visionOS and HLS streams
- Home and Search from YouTube Music, playback through YTMKit, Settings with player styles and crossfade
- *(player)* Reorder and remove in Up Next, shuffle, Controls menu, Space to play
- Menu bar player with the song, controls and what's next
- Full-window Now Playing with living artwork, cover, controls and Up Next
- Floating mini player (Window › Mini Player, ⌥⌘M)
- *(kit)* Signed-in sessions, account and Liked Music, Premium web streams with the EJS solver
- Sign in with Google (session kept in the Keychain), account menu and Liked Songs
- New app icon, two songs flowing into one
- The main window follows the approved design
- The window's frame follows the approved design
- Album, playlist and artist pages
- Explore, radio and Autoplay
- Your Library, with playlists, albums, artists and History
- Songs you play go into your YouTube Music history
- Synced lyrics and related songs in Now Playing
- Add songs to playlists, make new playlists and dislike songs
- Download songs, albums and playlists to play offline
- A menu bar player, Dock menu controls and a sleep timer
- The floating bar and sidebar player follow the design, with volume and AirPlay
- A mini player with the cover, or as a compact strip
- Settings for startup, notifications, sound, lyrics and your account
- Show what you're playing on Discord
- In-app updates: ytms checks for new versions and installs them in place
- Check for updates hourly

### Bug Fixes

- Toolbar player in two glass pieces, Now Playing closes again, sharp video covers
- Song artwork in the toolbar no longer clipped or letterboxed
- Clicking a song no longer freezes the app while it loads

### Performance

- Stream songs a segment at a time so long mixes start in about a second, and seek exactly

<!-- generated by git-cliff -->
