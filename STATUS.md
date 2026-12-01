# Status

## Now: v0.2.0 (2026-12-01)

- **Fix: the scan button found no random warlocks** (only guild members, via the free sightings). v0.1.0 sent SendWho's structured `classIDs = {9}`, which on Forever means EXCLUDE warlocks. Scans now send plain text (`c-"Warlock" 59`), the same thing as a typed /who. The race split had the same inversion and is fixed too. A simulated server in the tests now applies the exclude semantics.
- Watch level defaults to **59** (busy realm). Saves from v0.1.0 move from 57 to 59. `/dread watch 57|58|59` changes it; tabs and tooltips follow.

## v0.1.0 (2026-12-01)

First build. In game: the guild sightings worked; scans returned no warlocks (fixed in v0.2.0).

- Scan button (movable with shift-drag, bindable under Key Bindings > AddOns). The 60s timer arms it (it glows, "Scan now"); a click sends one /who. Right-click opens the list.
- Rotation: level 60, then 59 (watch level), warlocks only. A query that hits the 50 cap splits into single levels, then into one query per race; splits retry the parent after 6h.
- Database (account-wide, per realm): watching (59 by default), fresh (seen below 60, then at 60, with the ding window), new60 (first seen at 60 after 6h of scan coverage), baseline (already 60 while the database was new), old60 (after 7 days), dismissed.
- Free sightings with no /who cost: mouseover, target, nameplates, group, online guild members, and any /who you type yourself.
- List window: Fresh 60s / Watching 59 / All 60s. Left-click a row puts `/who Name` in your chat box; right-click to dismiss.
- `/dread` help lists every command. `/dread inject LEVEL Name` fakes a sighting for testing; `/dread clearinjected` removes them.

## Next up (in game)
1. Install the folder, then do a FULL client restart (a new addon folder is not picked up by `/reload`).
2. Update to v0.2.0 (replace the folder; `/reload` is enough for an existing folder). Click Scan twice (60, then 59). Check the Who window does NOT pop open and the Watching / All 60s tabs fill with non-guild warlocks. Then `/dread debug` and send the output: it shows the exact /who text sent, rows vs total, and the cap.
3. Bind a key (Key Bindings > AddOns > Dreadsteeders) and check the key scans once per press.
4. `/dread inject 59 Test Lock`, then `/dread inject 60 Test Lock`. Check the chat line, the "1 new" badge and the Fresh tab. Then `/dread clearinjected`.
5. `/reload` and check the list survives (SavedVariables check).
6. Play a session with it armed, then send `/dread stats`.

## Unverified on Forever
- The 50 result cap and the server throttle between /who queries (the addon keeps a 5s gap).
- That `c-"Warlock" 59` text queries return only warlocks (debug's "other classes" count should be 0).
- `GetWhoInfo` field names at runtime (they match Blizzard's docs) and whether `fullName` carries a realm suffix.
- Unregistering `LFGWhoListFrame`'s event works without taint warnings.
- The CLICK binding fires on key down or up as the ActionButtonUseKeyDown setting says.
- Warlock races per faction on Forever (the race split uses whatever `GetWhoRaceFilters` returns).
- On a busy realm, level 60 per race may still hit the 50 cap (counted as cap hits in `/dread stats`). If so, the next split dimension is zone (`z-"Zone"`).

## Then
- Zone hint: flag fresh 60s seen in zones tied to the level 60 mount quest (verify the zones on Forever first).
- Share sightings with your own alts through addon comms, so one database covers more hours.
- `/dread export` to CSV.
