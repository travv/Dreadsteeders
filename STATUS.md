# Status

## Now: v0.1.0 (2026-12-01)

First build. Not yet run in game.

- Scan button (movable with shift-drag, bindable under Key Bindings > AddOns). The 60s timer arms it (it glows, "Scan now"); a click sends one /who. Right-click opens the list.
- Rotation: level 60, then 57-59, warlocks only. A query that hits the 50 cap splits into single levels, then into one query per race; splits retry the parent after 6h.
- Database (account-wide, per realm): watching 57-59, fresh (seen below 60, then at 60, with the ding window), new60 (first seen at 60 after 6h of scan coverage), baseline (already 60 while the database was new), old60 (after 7 days), dismissed.
- Free sightings with no /who cost: mouseover, target, nameplates, group, online guild members, and any /who you type yourself.
- List window: Fresh 60s / Watching 57-59 / All 60s. Left-click a row puts `/who Name` in your chat box; right-click to dismiss.
- `/dread` help lists every command. `/dread inject LEVEL Name` fakes a sighting for testing; `/dread clearinjected` removes them.

## Next up (in game)
1. Install the folder, then do a FULL client restart (a new addon folder is not picked up by `/reload`).
2. Click Scan once. Check the Who window does NOT pop open and chat stays quiet. Then `/dread debug` and send the output: it shows rows vs total and whether other classes slipped through the class filter.
3. Bind a key (Key Bindings > AddOns > Dreadsteeders) and check the key scans once per press.
4. `/dread inject 59 Test Lock`, then `/dread inject 60 Test Lock`. Check the chat line, the "1 new" badge and the Fresh tab. Then `/dread clearinjected`.
5. `/reload` and check the list survives (SavedVariables check).
6. Play a session with it armed, then send `/dread stats`.

## Unverified on Forever
- The 50 result cap and the server throttle between /who queries (the addon keeps a 5s gap).
- That the structured `classIDs` filter is honored (debug's "other classes" count shows it).
- `GetWhoInfo` field names at runtime (they match Blizzard's docs) and whether `fullName` carries a realm suffix.
- Unregistering `LFGWhoListFrame`'s event works without taint warnings.
- The CLICK binding fires on key down or up as the ActionButtonUseKeyDown setting says.
- Warlock races per faction on Forever (the race split uses whatever `GetWhoRaceFilters` returns).

## Then
- Zone hint: flag fresh 60s seen in zones tied to the level 60 mount quest (verify the zones on Forever first).
- Share sightings with your own alts through addon comms, so one database covers more hours.
- `/dread export` to CSV.
