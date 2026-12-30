# GarminSmartwatchKit — experimental

> **Experimental.** In use on a Garmin fenix 9 Pro; watch commands haven't been tested on a watch yet. Don't rely on it for treatment decisions.

Garmin (Connect IQ) as a LoopKit `SmartwatchManager` plugin, for hosts such as [Trio](https://github.com/nightscout/Trio) and Loop.

It is derived from Trio's `GarminManager`, `GarminWatchState` and `GarminWatchSettings` (Trio contributors, MIT). The Connect IQ code is Trio's. What changed is where the data comes from: the plugin builds the Garmin watch state only from what it reads from its host (`SmartwatchManagerDelegate`) after `hostDataDidChange`, and keeps its devices and settings in its own `rawState`.

## What it does

- Sends glucose (with 2 h of history for SwissAlpine, the complication app and LoopGraph, readings at least 5 minutes apart whatever the CGM, 24 entries at most), trend, delta, IOB, COB, last loop, temp or scheduled basal, ISF, eventual glucose, sensitivity ratio and target to:
  - a watchface: Trio, SwissAlpine, or none;
  - one watch app, next to the watchface or instead of it: Trio WatchAID or Loop WatchAID (each only in its own host), Trio Complication, Trio-WatchControls, or none;
  - one datafield: Trio, SwissAlpine, [LoopGraph](https://github.com/elnjensen/LoopGraphDatafield) (Eric Jensen; not in the Connect IQ store, built and installed by the user), or none.
- Each watch app gets only the parts it reads (LoopGraph: the forecast cone), and history only if it shows it.
- **Watch commands, off by default** (*Enable Watch Commands*), from [Tai](https://github.com/mountrcg/Tai) and its Garmin v1 message format: log carbs, start and stop overrides and temp targets (in hosts that have them). Boluses and meal boluses are always refused.
  - **One app:** only the command app's commands run. That is the watch app chosen under Watch App; with none, no app can send. Trio WatchAID is refused in Loop, and Loop WatchAID in Trio.
  - **One watch:** commands run only from the command watch. With one watch chosen, turning commands on picks it; with several, the user does, and until then none can send. Removing or replacing the command watch leaves none picked; no other takes over. Glucose still goes to every watch.
  - Each host applies these rules only for itself. Only one app can run the pump, so with a second one on the phone (for testing, say), turn commands on only in the app that runs it.
  - The app and the watch are checked when a command arrives and again right before it runs. Turning commands off, changing the app or the watch, or deleting the plugin cancels commands that are still waiting.
  - A command older than 30 s, or more than 5 s ahead of the phone's clock, is refused. A repeated request gets the first answer again and doesn't run twice.
  - The answer goes only to the app that asked. Only the command app on the command watch gets the preset list; an app that may no longer send commands is told they are off, and keeps getting glucose.
  - The host applies its own limits, such as the maximum carb entry.
- Settings: watches (chosen in Garmin Connect), watch apps, commands, display values and glucose colours. Trio Complication saved as the watchface by an earlier version becomes the watch app, with no watchface.
- Logs go to the host's device log.

## Using it

- **Frameworks:** `GarminSmartwatchKit` and `GarminSmartwatchKitUI`, for hosts that link plugins (Trio).
- **Plugin bundle:** `GarminSmartwatchPlugin.loopplugin`, for hosts that load plugin bundles (Loop). Loop's Garmin and personal builds load it and offer it in Add Watch like any watch.
- **Dependencies:** LoopKit and LoopKitUI (the `next-dev` API, as Loop and Trio since #1718 use) from the host's workspace, and Garmin's [Connect IQ SDK](https://github.com/garmin/connectiq-companion-app-sdk-ios) (Swift package).
- **Host app:** needs a URL scheme (Garmin Connect calls back with the chosen watches; the host passes that URL to `hostDidReceiveURL`) and `LSApplicationQueriesSchemes` for Garmin Connect (`gcm-ciq`), as Trio and Loop's Garmin and personal branches have. `hostDidReceiveURL` accepts any `device-select-resp` URL, and any app can open the host's scheme. At worst that changes the list of watches: it can't send a command or pick the command watch, though replacing the command watch stops commands until the user picks one.

The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`; the generated project is committed.

## Screenshot

Until 2026-11-09 Loop's personal build listed Garmin as coming soon, as below; it now offers Garmin like any watch:

<img src="docs/loop-add-watch-coming-soon.png" width="220" alt="Loop's Add Watch: Pebble, and Garmin marked Coming soon">

## Licence

MIT. See `LICENSE`, which keeps Trio's copyright notice.
