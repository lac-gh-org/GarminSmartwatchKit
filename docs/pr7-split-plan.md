# Splitting dabear's PR #7 into smaller PRs

dabear/GarminSmartwatchKit#7 ("Garmin watch commands, multiple datafields and
delivery fixes", branch `garmin-watch-commands`, 32 commits) ports mountrcg's
watch commands from Tai. On 2026-12-07 dabear agreed it needs reworking and left
the split strategy to us; #7 stays open for reference and won't merge as is.
ps2 reviews from the core outward: LoopKit, then Loop, then existing modules,
then new ones.

This file is for the fork only: leave it out of upstream PRs.

## How we work

- Claude never commits or pushes. One small uncommitted change at a time; the
  user reviews, commits and pushes. Claude gives the commit message.
- Each part is a fresh branch from current dabear/main, created with
  `--no-track` so nothing offers to push to dabear.
- Cherry-pick dabear's commits from `garmin-watch-commands` where they fit, so
  his authorship is kept. Credit mountrcg and Tai for anything from his apps.
- Don't copy blindly: keep what's good and fits, follow what Loop and Trio
  already do, no hacky workarounds (e.g. no patches to private Connect IQ SDK
  classes).
- Guardrails use LoopKit's `SmartwatchActionError` (dabear's standard).
- No "dev" in code comments or commit messages.
- Add the person responsible as a reviewer on every PR. Add ps2 too, by his real
  GitHub handle, on anything that touches commands.

## The parts, in order

Parts already on main drop out: delivery by send result, Garmin state on the
main thread, forecast format per watch app, and the SwiftUI settings (546e8fc).

1. **Small fixes** (merged, #11): COB rounded to 2 decimals (2aff06f), drop the
   `PluginComingSoon` key (1807013).
2. **Several datafields + LoopGraph** (merged, #12), display only. Covers:
   - up to 3 datafields, carrying over the old single choice;
   - a legacy key that never names LoopGraph (7d0d704);
   - mountrcg's predicted-glucose keys (6750382), each pair with its own date
     (2d527a5);
   - LoopGraph under both IDs (from 8189071).
3. **Command protocol, not wired in** (merged, #13): envelope, router, request
   cache, command store, with their tests. No behaviour change.
4. **Carbs, overrides and temp targets**, in two PRs (4a and 4b, see below), behind
   *Enable Watch Commands* (off by default). Main takes no command from a watch before
   secure pairing (4c) is in. Covers:
   - carbs, overrides, temp targets and presets;
   - one command app with ownerMode notices (9383437);
   - stand-down when the plugin is deleted (f26d7cf);
   - preset requests answered only for the command app (8d84421);
   - only state while commands are off (f39ac2a);
   - the watch's `RemoteRequest` passed with carb entries (6627b6d, afb57ee).
5. **Bolus and meal bolus**: waits for the prerequisites below.
6. **Settings wording and dialogs**: footers, delete confirmation, the
   watchface-change flow (61e1ed0, bb331dd, 1b144ab, e8d9f07, ff6ac80).

## PRs we depend on

dabear's, not ours. The plugin type isn't in LoopKit or Loop until they merge, so our
plugin reaches users only after them. Status on 2026-12-13: all three open, and back to
draft since 2026-12-12, because Pebble firmware 4.48 blocks dabear's Pebble plugin. They
may still change.

- [LoopKit#684](https://github.com/LoopKit/LoopKit/pull/684): the plugin type every
  call to the host goes through. ps2 requested changes on 2026-12-09 (SwiftUI); dabear
  made them and asked for another look.
- [Loop#2646](https://github.com/LoopKit/Loop/pull/2646): Loop as the host. Waits for
  LoopKit#684.
- [LoopWorkspace#569](https://github.com/LoopKit/LoopWorkspace/pull/569): puts them
  together and adds the Pebble plugin.

**Read the new commits and comments on all three before starting a part**, and again
before opening its PR. An API change there means moving our host branches, the Kit tests
`host_ref` and the kit together. Raise API questions with dabear; don't work around them.

Open there and touching part 4: whether carb entries should carry fat and protein for
Trio (LoopKit#684, 2026-12-11). dabear leans towards a separate call that Loop hides. It
could change the carb call in 4b; 4a only sees our own `GarminCommandHost`.

## Part 4 in detail (written 2026-12-12)

dabear's main is b497440. #7's code is on `upstream/garmin-watch-commands`; line
numbers below are from its tip. mountrcg's Tai `dev` was compared with the port on
2026-12-12: no command changes to bring over. Its delivery recovery is not merged
there (see Later).

Split in two, so main never has a switch that does nothing:

- **4a, branch `command-processor`**: the processor and its tests, not connected.
  Merged 2026-12-13 as [#14](https://github.com/dabear/GarminSmartwatchKit/pull/14)
  (f19e03c).
- **4b, branch `watch-commands`**: the switch, the command app, the connection.

### Rules for both

- **Only ever one app may send commands (decided 2026-12-13).** The phone decides it,
  not the watch: `GarminCommandApp(settings)` is one value, and every command's app ID
  must equal that app's, checked on arrival and again right before anything is done. A
  change of command app also revokes what is still pending. Keep it one value: never a
  list of allowed apps, never an exception for one. `appUUIDs` only says who may be told
  to stand down; it never grants anything.
- **And only from one watch (decided 2026-12-13).** Several watches can be chosen for
  data, but commands come from one of them. Built in 4b, where the watches are connected;
  nothing in 4a changes for it.
- Bolus and meal bolus are refused, with nothing logged: "Boluses from the watch
  aren't supported. No bolus was delivered." #7's text points at a switch that
  doesn't exist yet. Nothing from #7's bolus path comes along.
- **Request window: 30 s for every command (confirmed 2026-12-12).**
  #7 and Tai use 2 minutes. Loop's Apple Watch app uses 30 s for
  boluses and carbs (`WatchDataManager.addCarbEntryAndBolusFromWatchMessage`) and
  checks no age for presets. ps2 raised it for boluses, "not blocking". mountrcg
  measured about 1 s for delivery. The risk is a watch clock more than 30 s behind
  the phone: every command would be refused. Check it on the fenix in 4b.
- Commands dated up to 5 s ahead still run, as in dabear's Pebble plugin (the user,
  2026-12-14; #7 and 4a have 60 s). Changed in 4b; check the watch's clock in the test.
- Trio is AGPL-3.0-or-later since 1.0.2.133 and the kit is MIT: copy no newer
  Trio code into the kit.
- Kit tests: `kit_ref` = the branch, `host` = loop, `host_ref` =
  `kit-tests-loopkit-f08c462`.

### 4a: the processor

`git switch --no-track -c command-processor upstream/main`. Copy from #7 and trim,
as in part 3, with dabear as co-author. Two commits, each building by itself:

**Commit 1, the stored setting and the command app**

- `GarminWatchSettings.swift`: `isCommandControlEnabled` (off; missing or unreadable
  decodes as off), `GarminWatchControls` and `GarminCommandApp`. Without
  `isBolusCommandEnabled` and its `didSet`. Take nothing else from #7's version of
  this file: main has its own datafield, history and forecast code since part 2.
- `LICENSE`: #7's "Copyright (c) 2026 Tai contributors" line. Part 3 should have had
  it. Name only what is in main: the watch commands.
- Tests: `GarminWatchSettingsTests` with only the command tests (from 51, 67, 100,
  249), and `GarminCommandAppTests` with only its first suite (10 to 58, without
  "The bolus switch does not change the command app").

**Commit 2, the processor**, added to `GarminCommandProcessor.swift`:

- `GarminCommandHost` without `deliverBolus`, `maximumBolus`, `supportedBolusVolumes`
  and `latestGlucoseDate`.
- `GarminCommandAuthorization` without the bolus switch.
- `GarminCommandProcessor`: `process`, `presets`, the checks, carbs, overrides, temp
  targets, the messages they use. Without `GarminCommandInsulinLane`,
  `minimumBolusInterval`, `maximumGlucoseAge`, `mealBolus…`, `bolus…`,
  `beforeCarbs`, `afterCarbs`, `mayHaveReachedPump`.
- **Insulin is refused at the top of `process`, before the request cache.** The cache
  saves every bolus it admits to `UserDefaults`, so a refused one must not reach it.
- `maximumCommandAge` is 30 s, with a comment that says why.
- `presets()` reports bolus off, `maxBolus` 0 and `bolusIncrement` 0.05, never 0: the
  watch apps step their picker by it.
- `SmartwatchActionError` cases that are only about boluses use the action's own
  failure text. Keep the `switch` without a `default`, so a new LoopKit case shows up.

Tests, `GarminCommandProcessorTests` (line numbers in #7):

- Keep: 99, 112, 148, 169, 206, 226, 245, 253, 266, 276, 285, 294, 302, 311, 316,
  330, 503, 512, 522, 537, 546, 557, 566, 576, 582, 589, 597, 610, 628, 641, 687
  (carbs only), 704, 721, 733, 782, 862. Use carbs where they use a bolus, the
  30 s limits in 99 (-61, -60, 0, 30, 31), and drop the bolus commands and bolus
  switch from 112, 148, 253 and 862.
- Add: bolus and meal bolus are refused, the host isn't called and the store stays
  empty; `presets()` reports bolus off.
- Add: for every combination of the settings that pick the command app, the same command
  sent by every known app and an unknown one is accepted from exactly one app or none,
  and from none while commands are off.
- Leave for part 5: 129, 138 (redo with the command switch), 340 to 499, 662, 676,
  746, 768, 799, 820, 846, and `GarminBolusChecksTests`.
- Helpers: `GarminFakeCommandHost` without its bolus members, `GarminTestGate`,
  `GarminLogLines`. `GarminTestClock` is in main already: don't define it twice.
  `garminEventually` and `GarminProcessorRig` are for part 5.

Project file, by hand with #7's IDs (build file / file reference):

- `GarminCommandProcessorTests.swift` F92AA15E6973E932ED3F6C0D / 8EEA848DBBF332512D52D4FD
- `GarminWatchSettingsTests.swift` 538F2C5A8AFE18031D2C7474 / 81C47ACCE51A829ABAB17EBB
- `GarminCommandAppTests.swift` EFC224DAE2430A3B75E29B3C / 0ADA1B44113C2086C5064318

Done when: Kit tests pass, nothing outside the tests creates a processor, and the PR
to dabear's main has dabear and ps2 as reviewers. Nothing to test on a watch.

### 4b: turning it on

**Written and pushed** (2026-12-14, `watch-commands` 93df8a9). Kit tests passed on a6d8560,
which has all the code. Not tried on a watch yet; the PR waits for that and for secure
pairing (below). Its merge into `trio-app` conflicts in the manager, the settings and the
settings view.

Started from 4a's branch (9e036d3), which is now in main unchanged, so the PR shows only
4b's commits. Fixes to 4a's code go here too.

Built for Loop and Trio alike (decided 2026-12-13), and tested with both. The kit's own
text never names one host while running in the other.

Main's manager changed in part 2, so #7's manager code has to be fitted in by hand, not
copied.

- The *Enable Watch Commands* switch in the settings, with its footer.
- WatchControls registered while it is the command app; messages through the router;
  replies only to the app that asked.
- `GarminCommandHost` on the manager (#7, 1130 on), with the watch's `RemoteRequest`
  passed with carb entries (6627b6d, afb57ee).
- ownerMode notices (9383437): `Request.ownerMode`, the keys `active` and `owner`,
  `commandAppNotice` and its three envelope tests, all left out of part 3.
- Stand-down when the command app changes or the plugin is deleted (f26d7cf), presets
  only for the command app (8d84421), only state while commands are off (f39ac2a).
- **Commands off must not stop glucose (decided 2026-12-13).** In mountrcg's two apps
  `active: false` also stops them publishing glucose without blanking it, so an old reading
  stays looking current (from their code, not tried on a watch). So the phone never sends
  it: an app that may not send commands gets the preset list with `isCommandControlEnabled`
  off and empty lists. `active: true` only where an app stood down earlier has to be woken.
  This replaces the stand-down described above and below; the phone still accepts commands
  only from the one app on the one watch. Trio WatchAID and Loop WatchAID read whether commands are
  on from that list.
- `settingsWillChange` before new settings are stored, `revokeAll` on delete.
- **One command watch**, new, not in #7, which accepts the command app from every chosen
  watch (`isOnSelectedDevice`). Store the watch's ID with the settings. With one watch
  chosen it is that one; with several the user picks it under the switch, and until then
  no watch may send. Adding a watch never moves it; removing the command watch clears it.
  - Commands from any other watch are refused with a message saying so, and the command
    app there is told to stand down. Data still goes to every watch.
  - Changing or clearing it revokes pending commands, as changing the command app does.
  - Tests: the same command from two watches runs from one only; several watches with none
    picked; removing it; changing it while a command is pending.
  - Tell dabear and ps2 in the PR that this differs from #7, and why.
- Check that stopping an override or temp target when none is running counts as success
  in both Loop and Trio. The processor assumes it does.
- README, with ps2's line on which device-select URLs `hostDidReceiveURL` accepts, and
  the second suite of `GarminCommandAppTests` (207 on).
- ps2 should approve this PR and part 5; 4a doesn't need a close look from ps2.
- Likely two or three commits: host and router, then notices and stand-down, then the
  switch last.

Test on the fenix 9 Pro with Trio: carbs, override and temp target start and stop, the
same request twice, commands off, the wrong app, the 30 s window and the watch's clock.
With Loop too, once `LoopWorkspaceGarminTest` has the newer LoopKit, Loop and
LupedSmartwatchKit that `TrioGarminTest` got on 2026-12-12.

### 4c: secure pairing, required for every command (2026-12-14)

The phone has to know who it is talking to, and that belongs in pairing. Carbs and overrides
need it too, as they can also lead to extra insulin.

- **Today:** only the watch's ID and the watch app's ID are checked, and neither is secret.
  No Garmin statement found on whether the Bluetooth link is encrypted. Even if it is, it
  doesn't prove which app is talking.
- **Direction, to be designed first** (`secure-pairing-design.md`): watch and phone agree
  on a key once, the first time commands are turned on. The watch shows a 6-digit code and
  the user types it into the phone (decided 2026-12-14; no camera, which would need a
  typed code as a backup anyway). Every command is signed. No key is sent over the link,
  unlike dabear's Pebble plugin, whose link is encrypted. Unsigned commands are refused;
  there is no switch to allow them.
- **Pair once:** no pairing again, except after a reinstall or when a key
  may have leaked. Turning commands off keeps the pairing. Being paired never allows a
  command by itself.
- **Signed glucose** for paired apps, so the watch knows it comes from Loop or Trio
  (useful, not a requirement). Its own PR later; commands don't wait for it. From then on pairing is also
  offered when the watch app is set up, and can be skipped (decided 2026-12-14). One
  pairing covers both, and glucose always works without it.
- It adds to the rule of one app on one watch, and replaces none of the checks.
- **Design before code**, shown to ps2 and dabear. Whether it goes into 4b's PR or one of
  its own is dabear's call, but main never accepts an unsigned command.
- mountrcg's two apps can't send commands until they support it, so tell him early. Until
  then Trio WatchAID and Loop WatchAID are the only ones that can: the PR that adds them, display
  only, can go to dabear before 4b.
- The test on a watch goes ahead without it. Commands off again afterwards,
  and no release with commands before this is in.

### Neutral wording in Complication and WatchControls (decided 2026-12-13)

In dabear's main these two are the only command apps, so Loop users get them too, but their
command screens say "Trio", even in "Not confirmed - check Trio before repeating". The phone
can't change that text.

- Neutral words, not the host's name: they are right before the phone has answered, and
  the kit sends nothing new for it (no "host" in the ownerMode notice). "Waiting for phone",
  "Enable on phone", "check phone before repeating", "No overrides".
- "Commands off for this watch" instead of "Commands off in Trio": also right on a second
  watch, where commands are on but belong to the other one.
- The app and complication names stay; renaming is up to mountrcg.
- Both apps are mountrcg's: ask first, then a small PR to each, in a session of its own
  once 4b's commands work on the watch. 4b doesn't wait for it, but the new wording should
  be out before Loop users get commands. Say so in 4b's PR.
- Until then, testing with Loop shows "Trio" on the watch.

### After 4b: commands in Trio WatchAID and Loop WatchAID (fork only)

The user's own command apps, in the look already refined. 4a and 4b name only
Complication and WatchControls because dabear's main has neither app; the checks and
the connection are the same for every command app.

- **Tested in one Trio build** (2026-12-14): the merge of 4b and the two apps as command
  apps go in together, as two commits, so the settings can switch between Trio WatchAID,
  Complication and WatchControls.
- **Kit, on `trio-app`** once 4b is merged there: Trio WatchAID and Loop WatchAID as
  `GarminCommandApp` cases, with their IDs in `appUUIDs`, and tests. The Watch App
  setting (0aa1398) decides: `watchApp` can be the command app while `isWatchAppEnabled`
  is on. Commands are only accepted from the app that fits the host (`GarminHost`); an
  unknown host uses the app the user chose. Until then the phone refuses theirs
  ("Commands are handled by another watch app"). Add both to the list in
  `sendCommandsOff` too, which names only Complication and WatchControls (4b, 38e82cd), or
  they are never told that commands are off; with a test.
- **Which one (decided 2026-12-13):** the Watch App while it is on, then Complication as
  the watchface, then WatchControls. Extend 4a's test over every combination to the Watch
  App setting and the hosts: never more than one. The settings show which app it is.
- **What the kit can't enforce:** Trio and Loop on the same phone each have their own
  command app and command watch, and can't see each other's. The host check keeps Trio WatchAID
  from Loop and Loop WatchAID from Trio, but Complication and WatchControls fit either. Turn
  commands on in only one of them.
- **Watch apps (`GarminSmartwatchApp`)**: carb, override and temp target screens with
  a confirm step (below), in the shared code, sending the v1 message format from part 3 and
  showing the phone's answer. Built on the branch `watch-commands` (2e51548, cce11a3,
  c533694), simulator only; into `main` once the test on the fenix goes well.
- **Opening the commands (decided 2026-12-12)**: one standard Garmin menu, not a screen
  of its own to scroll to. START opens it on every watch.
  - Garmin's own marks, no "+" of ours (decided 2026-12-13): the tab at the right edge on
    Venu 4, Venu X1 and vivoactive 6 (`View.setActionMenuIndicator`), the mark beside START
    on all others.
  - Neither shows until commands work, and then only while they are on, so the phone has
    to tell the watch (see `active` and `owner` in 4b).
- **Confirming (decided 2026-12-13):** never by holding a button, as the watch's own
  shortcuts use that and an app can't turn them off.
  - Five-button watches: a Garmin menu with the action itself ("Log 45 g", "Start
    Exercise"), selected at first, and "Cancel" below it. The action opens the
    confirmation screen touch watches have, with the amount or name large and "Press START
    to log" instead of the circle. START there sends it, BACK cancels. It ignores START for
    its first half second, so a double press in the menu can't send.
  - Touch-first watches: hold the circle for 3 s. Only a hold on the circle counts, with
    some margin around it; a ring shows the progress, "Hold to log" shows from the start,
    and letting go early sends nothing. Try it with a real finger before anyone relies on it.
  - Boluses (part 5) add a 5-second countdown after that, showing the amount (the user,
    2026-12-13). BACK or leaving the app stops it: nothing is sent, and the watch says "Not
    sent" with a buzz. Show ps2 and the Trio developers before building it.
- Bolus waits for part 5, as everywhere.
- To dabear's main only once the two apps are there.

Test on the watch as in 4b, Trio WatchAID with Trio and Loop WatchAID with Loop. Also check that
WatchControls and Complication are refused while one of them is the command app, and
that each host refuses the other host's app.

## Screens of Trio WatchAID and Loop WatchAID (fork only, designed 2026-12-12)

As close to each project's Apple Watch app as a button-first watch allows. Apart from the
commands menu above, none of this waits for part 4. Mockups, on the user's computer only:
`button-first.png` and `loop-two-screens.png` in `GarminSmartwatchApp/bin/bauble-mockup`.

**Trio WatchAID: built** (2026-12-12, `GarminSmartwatchApp` b8259d6 to 0775ba7). Watch app only;
the phone already sends what it needs. The mockup's details gave way to these:

- **Screen 1, the bauble:** Trio's gradient ring and trend triangle, with the glucose
  (white in range), the reading's age and the delta inside, and IOB and COB below. An
  unknown trend points the triangle sideways, as in Trio's Apple Watch app.
- **The loop ring around it:** green up to 5:30 since the last loop, yellow up to 10:30,
  then red, as in Trio, with a glow on AMOLED only. Grey when the reading is stale or the
  loop time unknown. The kit sends "31 minutes ago" for unknown, so the watch takes a loop
  time that fits that as unknown.
- **Screen 2, the graph:** the glucose row over a taller graph, and time in range along the
  bottom with its percentage above it. No IOB, COB or basal. The 180 and 70 beside the graph
  go (decided 2026-12-13: they take too much space); its lines stay and the graph gets
  the room.
- **Under IOB and COB, basal again** (decided 2026-12-13): one small line, as Trio's
  phone shows the rate and button-first watches leave that spot empty. While an override or
  temp target runs, its name is there instead, purple or green as in Trio. The same on every
  watch. Left out where it would crowd the smallest screens. No basal on the graph screen.
  Built (`GarminSmartwatchApp` 38d19ef, 096cc63).
- Up and down, or a swipe, switch screens. No page indicator: Garmin's own is a bar the
  user doesn't want. A reading stays stale at 12 minutes.
- **Both apps and their glances:** IOB, COB, basal and the forecast go stale at each host's
  own limit, Trio 10:30 and Loop 16:00 (it was 15:00 for both).

Still to check: on the watch, that the loop ring doesn't flicker yellow between loops; in
the simulator, both glances with the new limits.

**What is running, display only** (decided 2026-12-13; doesn't wait for 4b): the phone sends
the running override, temp target or Loop preset in the status message, so it shows with
commands off too, and on every watch. It gives the watch nothing to act with.

- First status entry, only to Trio WatchAID and Loop WatchAID: `override` and `tempTarget` (the
  names; left out when none runs) with `overrideEnd` and `tempTargetEnd` (milliseconds;
  left out when open-ended). One not started from a preset is "Override" (in Loop "Preset")
  or "Temp target". In the kit since f212213.
- The watch drops a name at its end time, even away from the phone, and treats it as old
  when IOB and COB are.
- Kit on `trio-app`, mostly `GarminWatchState.swift`, which 4b doesn't touch. Trio and Loop
  need no change. Loop WatchAID only reads it for now and shows it with its new main screen.

Later, each needing a kit change: the user's own low and high limits (the watch uses 70 and
180), and IOB with two decimals for Trio (`formattedIOB` rounds to 0.1).

Each app follows its own host's timings and details, and its Apple Watch app where it can.

**Loop WatchAID, next:** once Loop on the phone has the new kit, so it can be tested.
Two screens as well, switched as in Trio WatchAID, in the shared code: with everything below on
one screen it was too crowded.

- **Screen 1, the main screen:** Loop's circle, a big glucose number and the trend arrow
  in one row; under it the reading's age and the delta, the predicted glucose, and IOB
  and COB. The row is wide: check that it fits the smallest screens.
- **Loop's circle:** green up to 6 minutes, then grey; a gap at the top when automatic
  dosing is off, and then its color follows the reading's age instead of the loop's.
  Needs a small kit change: send `isClosedLoop`, which the kit has but the watch doesn't
  get. Loop also greys it on a device issue, which the kit isn't told.
- **Predicted glucose** ("→ 105"), from `eventualBG`, already sent. If the arrow reads as
  a trend on the watch: "Eventually 105".
- **The running preset** under IOB and COB (decided 2026-12-13), display only, as the
  names in Trio WatchAID.
- **Screen 2, the graph:** as Trio WatchAID's, in Loop's look as now (dots, dashed forecast,
  target band), without 180 and 70 beside it. No circle, IOB or COB. Perhaps 1 h back and 1 h
  ahead to start with, as Loop's, instead of 2 h and 1 h.
- No basal on either screen, as Loop's Apple Watch app never shows a rate; the glance
  keeps it.
- In the commands menu, Loop's own words: Presets, not Overrides and Temp targets.

## Part 5 prerequisites (ps2's review, 2026-12-06)

- Secure pairing (4c) in, with boluses signed like every other command.
- LoopKit #684 (`recommendBolusForCarbs`) and #707 (`RemoteRequest`) merged
  first.
- **The host's recommendation is shown before the user confirms.** This is ps2's
  main blocker for Loop. It needs a recommendation request/response in the v1
  message format; agree it with mountrcg before writing it. Whether to also
  refuse amounts above the recommendation (`.exceedsRecommendation`) is a
  separate decision.
- The recent-glucose check (15 min) leaves out manual and display-only readings
  (#7's `GarminSmartwatchManager+BolusChecks.swift`).
- **The request window is 30 s, as in Loop's Apple Watch app** (#7 has 2 min in
  `GarminCommandProcessor.swift`). Decided on 2026-12-08. Check on
  a watch that Garmin delivery fits.
- Phone boluses also start the 6-minute hold. Use the host's dose history or
  IOB, not only the watch's own boluses.

The rest of #7's bolus part comes along as is:
- *Allow Bolus Commands*;
- request age, the hold that survives a restart, a meal bolus checked before its
  carbs are logged, repeat request IDs answered without running twice;
- the safety-audit fixes (3d5bbca) and clear acks (acb80ec).

## Later

- Tai PR #50's link re-registration after repeated DeviceNotAvailable or
  MaxRetries, with backoff and foreground only, as its own kit PR.
