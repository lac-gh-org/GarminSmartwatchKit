# Changes on lac-gh-org's `trio-app` not yet in dabear's `main`

What this fork's `trio-app` carries beyond dabear/GarminSmartwatchKit `main`, so
each can go upstream as its own small PR. Both our Trio and Loop branches use
`trio-app`.
Keep this list up to date with each change; drop an entry once it's merged.

This file is for the fork only: leave it out of upstream PRs.

## Merged upstream

- **Loop fixes**, PR #3 (2026-11-16): plugin binary as a dynamic library,
  insulin sensitivity in Loop's unit, the host's own glucose readings.
- **Other apps' readings fill the host's gaps**, PR #4.
- **Settings decode one by one**, PR #5.
- **Time in range**, PR #6.
- **Payload per watch app**, PR #9.
- **24 entries at most for SwissAlpine and the complication app**, PR #10
  (2026-11-26).
- **PR #7, parts 1 to 3**: small fixes (PR #11), several datafields and LoopGraph
  (PR #12), command protocol (PR #13), merged 2026-12-09 and 2026-12-10.

trio-app merged dabear's main up to b497440 (parts 1 to 3, and settings that close
through the host's dismissAction) on 2026-12-12.

## Still to PR, in a sensible order

Wait until the first parts of dabear's PR #7 (watch commands) are in, so these
don't add to its conflicts.

1. **Trio WatchAID and Loop WatchAID** (6c9a494, split in two in 39f1de2, then a setting of their
   own): the two sideloaded watch apps, with the host's full 3 h at 5-minute spacing.
   The host's own app is a choice under *Watch App*, next to Complication and
   Trio-WatchControls (4b), so it can be used with any watchface; a note says that both may use more
   battery. `GarminHost` tells the host by its name; an unknown host chooses the app.
   A saved app of the other host is switched when the settings are restored, and one
   saved in the watchface's place carries over to the switch. Needs `hostName` from 2.
   dabear is fine with the two apps (2026-12-12). Wants the watch apps public, or at
   least linked, first.
2. **Host name** (4608d2a): `host` ("Trio", "Loop", from CFBundleDisplayName) in
   the first entry, for display only. Watch apps must work without it. Its property is
   `declaredHostName` since the merge of part 4b, whose `hostName` is for texts.
3. **Glucose Colors hidden for a Loop host** (7eb8e4b): needs 2. Uses the host name
   because nothing in the delegate exposes the host's look; raise this with dabear
   (his rule: no functionality from the host name when the delegate exposes it).
4. **What is running**: the running override (Loop: preset) and temp target, as
   `override`, `overrideEnd`, `tempTarget` and `tempTargetEnd` in the first entry, for
   display only and whether or not commands are on. Only Trio WatchAID and Loop WatchAID get
   them, so needs 1.
5. **Commands from Trio WatchAID and Loop WatchAID**: as with Complication and Trio-WatchControls in 4b,
   the chosen watch app is the command app, here only if it fits the host. Still one app,
   never two. Needs 1 and part 4b.

Possible follow-up to time in range: Trio has its own Statistics Range and lower
limit (`homeStatsPanelRange`, `timeInRangeType` 70/63) that the kit can't see, so on
Trio the watch can differ from Trio's home panel. Matching it needs a new optional
delegate call in LoopKit's SmartwatchManagerDelegate (default `nil`, so Loop needn't
change), Trio's adapter, and the kit preferring the host's values.

## Host side, not in this repo

Our host branches are dabear's tips plus one commit each: the kit from this fork
(`.gitmodules` URL and pointer). Nothing host-side is waiting for a PR. Rebuilt on
2026-12-06: TrioGarminTest `watch-plugins-test-trio-app` (old history in tag
`trio-app-before-rebuild`), LoopWorkspaceGarminTest
`smartwatch-manager-review-garmin-app` (tag `loop-before-rebuild`).

Add any host change here before committing it, so it reaches dabear's branches.

## Fork only, never upstream

- The old Trio App entry (ce95517, c836811; another app than today's Trio WatchAID),
  removed again in ff0a8d0: net zero.
- 2c7dd81, reverted by 910df21: net zero.
- 61ef5d2, the test helper rename after dabear's SmartwatchManager rework (his main
  made the same rename in fb83e6c; check nothing else is left in it).
- This file.

The kit's tests need LoopKit next-dev (dabear's 8e8ef67), so "Kit tests" CI runs
them in Loop's workspace until Trio's LoopKit is on next-dev. Trio builds still
compile the kit's code, just not its tests.
