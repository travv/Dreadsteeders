# Status

## Now: v0.6.0 (2026-12-01)

- **New look** (Travis: prettier, sleeker, not glass). Flat dark Dracula window: darker header with the title in purple, flat tabs with a colored underline and live counts, a status card (stage chip such as ZONE 4/23, next query, thin progress bar, last result), small-caps column headers, zebra rows with hover highlight, colored cells (green fresh ding, orange probably-new, purple 60, cyan 59). Flat Scan buttons: purple when armed (soft pulse), neutral when ready with the re-arm countdown on the right, dimmed while waiting. Green "N new" pill on the floating button. Geist fonts bundled. Untested in game: send a screenshot of the window and the floating button.

## v0.5.0 (2026-12-01)

Travis: checking ~200 watched 59s one name per /who is far too slow. (Friends-list watcher, chat keywords and Felsteed check offered and declined.)
- **Batched name checks.** /who's `n-"..."` matches part of a name, so `c-"Warlock" 60 n-"ogg"` checks every watched name containing "ogg" at once. A greedy set cover picks 2-4 letter parts (never across the space) shared by many due names and by at most 30 known 60s. Simulated: 200 watched vs 300 known 60s = 35 queries for all of them, the first 8 cover 117 (prefix mode: 71). Capped replies don't mark names checked and bench that part for 6h. `/ds checks N` = queries per cycle (default 8; v0.4.0's 5 migrates to 8). `/ds match prefix` if /who only matches name starts.
- **Measured gap.** Auto gap starts at 3s, +1s per dropped reply (max 8), -1s after 30 good replies (min 2). A reply up to 10s late still counts as ours. `/ds gap N|auto`. Band and stats show the gap and the average reply time.

## v0.4.0 (2026-12-01)

From the first in-game screenshots (v0.3.0 working: 214 tracked, 82 at 59, 95 at 60; Forever-only zones like Darrowmere Lake, Mazthoril and Summit of Eternity were learned automatically).
- **Progress shown.** Window band under the title: "Next: level 59 in Blackrock Depths", "zone 4 of 23 | step 12 of 50", and the last result ("14 warlocks (server had 87, showed 50)"). Floating button shows the next zone underneath it ("next: 4/23 Blackrock Depths").
- **5s wait shown.** Both Scan buttons count down "Wait 5s" after every /who (the window button is disabled; the floating one is grayed but still opens the list on right-click). No more "not scanning" chat lines for clicks during the wait.
- **Name checks feed Fresh 60s directly.** After the broad pass, each cycle checks up to 5 watched 59s by name (`c-"Warlock" n-"Name"`), oldest seen first, skipping anyone seen in the last 15 minutes. A watched 59 found at 60 this way is Fresh even when every 60 query is capped. `/ds checks N` (0-20). 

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
2. Update to v0.5.0 (replace the folder, `/reload`). FIRST type `/who n-"ogg"` using 3 letters from the MIDDLE of a name on your Watching list. If that player shows up, the default contains mode is right; if not but `/who n-"Nib"` (a name start) works, run `/ds match prefix`.
3. Click through the name-check stage and watch the band: 'names with "ogg" (14 watched)', then 'Last: ... 14 checked, 0 now 60'.
4. After about 30 scans, send `/ds stats` (gap, timeouts, average reply). Check the Who window does NOT pop open and the Watching / All 60s tabs fill with non-guild warlocks. Then `/ds debug` and send the output: it shows the exact /who text sent, rows vs total, and the cap.
3. Bind a key (Key Bindings > AddOns > Dreadsteeders) and check the key scans once per press.
4. `/ds inject 59 Test Lock`, then `/ds inject 60 Test Lock`. Check the chat line, the "1 new" badge and the Fresh tab. Then `/ds clearinjected`.
5. `/reload` and check the list survives (SavedVariables check).
6. Play a session with it armed, then send `/ds stats`.

## Unverified on Forever
- Whether /who name matching is contains or prefix (step 2 above), and whether `n-"Two Words"` matches a two-word name (leftover full-name checks use it).
- The real /who throttle: does a too-fast /who get no reply (what auto gap assumes), a late reply, or an error line?
- The 50 result cap (confirmed by the "server had N, showed 50" line in the band).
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
