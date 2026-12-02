# Dreadsteeders

A WoW: Forever addon that finds warlocks who just reached level 60.

It keeps a database of warlocks it has seen at level 59 (57 or 58 if you choose) and flags them when a later sighting shows them at 60. That gives you a list of fresh 60 warlocks with a time window for when each one dinged ("between 2h and 5m ago").

## How it works

- **One /who per click.** The game only allows a /who from a real click or key press, so the addon never scans on its own. A timer arms the scan button every 60 seconds (it glows and says "Scan now"). Click it, or bind a key to it under Key Bindings > AddOns > Dreadsteeders. You can click any time for a manual pull.
- **Cycle.** Each click sends the next query in a cycle:
  1. The broad pass: level 60, then level 59, any zone.
  2. Name checks: up to 5 warlocks from the Watching list that no scan has seen for 15 minutes or more, asked for by name (`c-"Warlock" n-"Name"`). If one of them comes back at 60, that's a Fresh 60, however full the level 60 queries are.
  3. Every high-level zone in turn, at 60 and then 59 (`c-"Warlock" 60 z-"Burning Steppes"`). Zone queries find warlocks that the 50-player cap hides.
  Then it starts over. The window's top band shows what is scanning, what's next, "zone 4 of 23" and the step in the cycle; the floating button shows the next zone underneath it.
- **5 second wait.** After each /who both Scan buttons count down "Wait 5s" (the server limit) before they'll send again.
- **Zones.** The cycle starts from your faction's main cities plus the level 50-60 zones and dungeons. Any zone where scans see 59-60 warlocks joins it automatically. A zone that comes back empty twice in a row (at both 60 and 59) is skipped for 6 hours.
- **The cap.** If a query still returns 50 players, later rounds split it by race. `/ds watch 57` widens the watch level to 57-59 on a quieter realm.
- **Quiet.** Its own scans don't pop the Who window open or print to chat. If the Who window is already open, it won't scan, so your own results stay.
- **Free sightings.** Warlocks you mouse over, target, see on nameplates, group with, or see online in your guild are recorded too, and so is any /who you type yourself.

## What the list shows

| Tab | Who |
|---|---|
| Fresh 60s | Seen at 59, then seen at 60 (best). Also warlocks first seen at 60 once the database is established, shown grayed as less certain. |
| Watching 59 | The feed. Each one moves to Fresh 60s when seen at 60. |
| All 60s | Every level 60 warlock in the database. |

Left-click a row to put `/who Name` in your chat box. Right-click to dismiss someone.

For the first 6 hours of scanning, a warlock first seen at 60 is treated as "already 60", because the database has no history yet. After that, a warlock first seen at 60 counts as probably new. Fresh entries age out after 7 days.

The database is account-wide and kept per realm.

## Commands

`/ds` opens the list (`/dread` also works). `/ds help` lists the rest: `scan`, `stats`, `watch 57|58|59`, `checks N`, `dismiss Name`, `undismiss Name`, `interval N`, `sound on|off`, `button on|off`, `debug`, `reset confirm`.

## What it never does

It sends nothing except the /who you click for. No chat messages, whispers, invites or automated input.

## Install

Download the zip from Releases, extract the `Dreadsteeders` folder into your Forever client's `Interface/AddOns/` folder, then fully restart the game.
