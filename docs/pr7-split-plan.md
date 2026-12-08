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

1. **Small fixes**: COB rounded to 2 decimals (2aff06f), drop the
   `PluginComingSoon` key (1807013).
2. **Several datafields + LoopGraph**, display only. Covers:
   - up to 3 datafields, carrying over the old single choice;
   - a legacy key that never names LoopGraph (7d0d704);
   - mountrcg's predicted-glucose keys (6750382), each pair with its own date
     (2d527a5);
   - LoopGraph under both IDs (from 8189071).
3. **Command protocol, not wired in**: envelope, router, request cache, command
   store, with their tests. No behaviour change.
4. **Non-insulin commands**, behind *Enable Watch Commands* (off by default).
   Covers:
   - carbs, overrides, temp targets and presets;
   - one command app with ownerMode notices (9383437);
   - stand-down when the plugin is deleted (f26d7cf);
   - preset requests answered only for the command app (8d84421);
   - only state while commands are off (f39ac2a);
   - the watch's `RemoteRequest` passed with carb entries (6627b6d, afb57ee).
5. **Bolus and meal bolus**: waits for the prerequisites below.
6. **Settings wording and dialogs**: footers, delete confirmation, the
   watchface-change flow (61e1ed0, bb331dd, 1b144ab, e8d9f07, ff6ac80).

## Part 5 prerequisites (ps2's review, 2026-12-06)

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
  `GarminCommandProcessor.swift`). The user decided this on 2026-12-08. Check on
  a watch that Garmin delivery fits.
- Phone boluses also start the 6-minute hold. Use the host's dose history or
  IOB, not only the watch's own boluses.
- One README line on which device-select URLs `hostDidReceiveURL` accepts.

The rest of #7's bolus part comes along as is:
- *Allow Bolus Commands*;
- request age, the hold that survives a restart, a meal bolus checked before its
  carbs are logged, repeat request IDs answered without running twice;
- the safety-audit fixes (3d5bbca) and clear acks (acb80ec).

## Later

- Bolus signing, as in the Pebble plugin: a per-session key and an HMAC over the
  amount and confirm time.
- Tai PR #50's link re-registration after repeated DeviceNotAvailable or
  MaxRetries, with backoff and foreground only, as its own kit PR.
- Commands in WatchAID.
