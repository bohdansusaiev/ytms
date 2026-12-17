<!--
Title: a conventional commit, as the line people read in the release notes:
"fix: See all on a channel's Videos shows every one, not just the first ten".
One PR does one thing. The rules and a filled-in example: AGENTS.md, Pull requests.
-->

<!-- What changes for the person using ytms, in a sentence or two, and why. -->

<!-- "Refs" and the issue's number; "Closes" only if merging should close it. -->
Refs #

<!--
Measured or seen on main and on this branch: the same Mac, kind of build, window and library. Pictures go here too.
Nothing to compare (docs, a refactor)? Say so and delete the table.
-->

| | Before | After |
|---|---|---|
| | | |

**Checked** <!-- Tick what you did, delete what doesn't apply, and add what you tried in the running app. -->

- [ ] `swift test` and `./scripts/lint.sh` pass
- [ ] `./scripts/e2e.sh`: … of … tests passed (it isn't on CI)
- [ ] A bug: its test was seen failing without the fix
- [ ] A page, list, row, card or the launch: measured, no slower than main (`PERFORMANCE.md`)
- [ ] A page, a list or the player: … fuzz rounds passed
- [ ] Anything people see: follows the approved design (link), and went through `DESIGN.md`'s checklist
- [ ] Anything saved: reads what older versions wrote, and an older ytms copes with what this writes
- [ ] No account, playlist names or pictures of someone's library

**Not checked:** <!-- What you didn't, or couldn't. -->
