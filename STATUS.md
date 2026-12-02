# Status

## Now: v0.4.0 (2026-12-01)

From the first in-game screenshots (v0.3.0 working: 214 tracked, 82 at 59, 95 at 60; Forever-only zones like Darrowmere Lake, Mazthoril and Summit of Eternity were learned automatically).
- **Progress shown.** Window band under the title: "Next: level 59 in Blackrock Depths", "zone 4 of 23 | step 12 of 50", and the last result ("14 warlocks (server had 87, showed 50)"). Floating button shows the next zone underneath it ("next: 4/23 Blackrock Depths").
- **5s wait shown.** Both Scan buttons count down "Wait 5s" after every /who (the window button is disabled; the floating one is grayed but still opens the list on right-click). No more "not scanning" chat lines for clicks during the wait.
- **Name checks feed Fresh 60s directly.** After the broad pass, each cycle checks up to 5 watched 59s by name (`c-"Warlock" n-"Name"`), oldest seen first, skipping anyone seen in the last 15 minutes. A watched 59 found at 60 this way is Fresh even when every 60 query is capped. `/ds checks N` (0-20). Unverified: that `n-"Two Words"` matches a two-word Forever name.

## v0.3.0 (2026-12-01)

- Slash command is now **`/ds`** (`/dread` and `/dreadsteeders` still work).
- **Zone cycle.** After the broad pass (60, then 59), the button walks every high-level zone in turn at 60 and then 59 (`c-"Warlock" 60 z-"Zone"`), then starts over. Seeds: own-faction main cities plus the 50-60 zones and dungeons (enUS names). Zones where 59-60 warlocks are seen twice are learned. A zone empty 4 queries in a row is skipped for 6h. A capped zone query splits by race within the zone.
- `/ds debug` lists the broad pass, the zones in the cycle, skipped zones and the next query. The button tooltip shows the cycle length.

## v0.2.0 (2026-12-01)

- **Fix: the scan button found no random warlocks** (only guild members, via the free sightings). v0.1.0 sent SendWho's structured `classIDs = {9}`, which on Forever means EXCLUDE warlocks. Scans now send plain text (`c-"Warlock" 59`), the same thing as a typed /who. The race split had the same inversion and is fixed too. A simulated server in the tests now applies the exclude semantics.
- Watch level defaults to **59** (busy realm). Saves from v0.1.0 move from 57 to 59. `/ds watch 57|58|59` changes it; tabs and tooltips follow.

## v0.1.0 (2026-12-01)

First build. In game: the guild sightings worked; scans returned no warlocks (fixed in v0.2.0).

- Scan button (movable with shift-drag, bindable under Key Bindings > AddOns). The 60s timer arms it (it glows, "Scan now"); a click sends one /who. Right-click opens the list.
- Rotation: level 60, then 59 (watch level), warlocks only. A query that hits the 50 cap splits into single levels, then into one query per race; splits retry the parent after 6h.
- Database (account-wide, per realm): watching (59 by default), fresh (seen below 60, then at 60, with the ding window), new60 (first seen at 60 after 6h of scan coverage), baseline (already 60 while the database was new), old60 (after 7 days), dismissed.
- Free sightings with no /who cost: mouseover, target, nameplates, group, online guild members, and any /who you type yourself.
- List window: Fresh 60s / Watching 59 / All 60s. Left-click a row puts `/who Name` in your chat box; right-click to dismiss.
- `/ds` help lists every command. `/ds inject LEVEL Name` fakes a sighting for testing; `/ds clearinjected` removes them.

## Next up (in game)
1. Install the folder, then do a FULL client restart (a new addon folder is not picked up by `/reload`).
2. Update to v0.4.0 (replace the folder; `/reload` is enough for an existing folder). Click Scan a few times: 60, 59, then the name checks (they start once watched 59s are 15 minutes old), then the zones. Check the window band and the line under the button follow along. Check the Who window does NOT pop open and the Watching / All 60s tabs fill with non-guild warlocks. Then `/ds debug` and send the output: it shows the exact /who text sent, rows vs total, and the cap.
3. Bind a key (Key Bindings > AddOns > Dreadsteeders) and check the key scans once per press.
4. `/ds inject 59 Test Lock`, then `/ds inject 60 Test Lock`. Check the chat line, the "1 new" badge and the Fresh tab. Then `/ds clearinjected`.
5. `/reload` and check the list survives (SavedVariables check).
6. Play a session with it armed, then send `/ds stats`.

## Unverified on Forever
- The 50 result cap and the server throttle between /who queries (the addon keeps a 5s gap).
- That `c-"Warlock" 59` text queries return only warlocks (debug's "other classes" count should be 0).
- `GetWhoInfo` field names at runtime (they match Blizzard's docs) and whether `fullName` carries a realm suffix.
- Unregistering `LFGWhoListFrame`'s event works without taint warnings.
- The CLICK binding fires on key down or up as the ActionButtonUseKeyDown setting says.
- Warlock races per faction on Forever (the race split uses whatever `GetWhoRaceFilters` returns).
- Zone names match what /who expects on Forever (seeded names are classic enUS; learned names come from /who itself). Check `/ds debug` for zones that get skipped though people are there.
- A full cycle is about 2 + 2 x zones clicks (around 45). `/ds interval 30` arms twice as often if that feels slow.

## Then
- Zone hint: flag fresh 60s seen in zones tied to the level 60 mount quest (verify the zones on Forever first).
- Share sightings with your own alts through addon comms, so one database covers more hours.
- `/ds export` to CSV.
